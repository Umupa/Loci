import Foundation
import LociMedia
import LociModel
import LociStore

/// Answers questions about items with the tool model. Questions and finished answers are kept in the item's
/// `chat.jsonl`; the answer being written lives in memory and is told word by word.
actor ChatDesk {
  private let context: LibraryContext
  private var answers: [EntityID: ChatAnswer] = [:]
  private var work: [EntityID: (task: Task<Void, Never>, generation: Int)] = [:]
  private var generation = 0

  init(context: LibraryContext) {
    self.context = context
  }

  func page(_ item: EntityID) async throws(HostError) -> ChatPage {
    let messages = try attempt { try context.store.chat(of: item) }
    let model = try await context.models.options().model(preferring: nil, for: .tool)
    return ChatPage(messages: messages, answer: answers[item], model: model)
  }

  /// Keeps `question` and starts answering it.
  func ask(_ question: String, about item: EntityID) async throws(HostError) {
    let question = question.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !question.isEmpty else { throw .invalidRequest("Ask something first.") }
    guard work[item] == nil else { throw .invalidRequest("An answer is still being written.") }
    let found = try attempt { try context.store.item(item) }
    let system = try await self.system(for: found)
    let asked = ChatMessage(id: context.environment.newID(), role: .reader, text: question, at: context.now())
    let history = try attempt { try context.store.chat(of: item) } + [asked]
    guard let stream = try await context.models.converse(ChatContext.turns(from: history), system: system) else {
      throw .invalidRequest("No model service is configured to chat.")
    }
    try attempt { try context.store.append(asked, toChatOf: item) }
    start(stream, for: item)
  }

  /// Answers the last question again, when it has no answer.
  func answerAgain(_ item: EntityID) async throws(HostError) {
    guard work[item] == nil else { return }
    let found = try attempt { try context.store.item(item) }
    let history = try attempt { try context.store.chat(of: item) }
    guard history.last?.role == .reader else { throw .invalidRequest("The last question has its answer.") }
    let system = try await self.system(for: found)
    guard let stream = try await context.models.converse(ChatContext.turns(from: history), system: system) else {
      throw .invalidRequest("No model service is configured to chat.")
    }
    start(stream, for: item)
  }

  func clear(_ item: EntityID) async throws(HostError) {
    work[item]?.task.cancel()
    work[item] = nil
    answers[item] = nil
    try attempt { try context.store.removeChat(of: item) }
    await context.notify([.chat(item)])
  }

  func close() async {
    let running = work.values.map(\.task)
    for task in running { task.cancel() }
    for task in running { await task.value }
  }

  private func start(_ stream: AsyncThrowingStream<String, any Error>, for item: EntityID) {
    generation += 1
    let current = generation
    answers[item] = .writing("")
    work[item] = (Task { await self.write(stream, for: item, generation: current) }, current)
  }

  private func write(_ stream: AsyncThrowingStream<String, any Error>, for item: EntityID, generation: Int) async {
    await context.notify([.chat(item)])
    var text = ""
    do {
      for try await delta in stream {
        guard work[item]?.generation == generation else { return }
        text += delta
        answers[item] = .writing(text)
        await context.notify([.chat(item)])
      }
      guard work[item]?.generation == generation else { return }
      let answer = text.trimmingCharacters(in: .whitespacesAndNewlines)
      let said = ChatMessage(id: context.environment.newID(), role: .model, text: answer, at: context.now())
      try context.store.append(said, toChatOf: item)
      answers[item] = nil
    } catch {
      guard work[item]?.generation == generation, !Task.isCancelled else { return }
      answers[item] = .failed(Self.reason(error))
    }
    work[item] = nil
    await context.notify([.chat(item)])
  }

  private func system(for item: Item) async throws(HostError) -> String {
    let store = context.store
    let notes = store.notes(on: .item(item.id)).value
    let highlights = notes.compactMap { note -> String? in
      if note.isWhole { return note.thought.map { "On the whole: \($0)" } }
      let words = note.excerpt ?? note.locator.quote?.text
      return switch (words, note.thought) {
      case (let words?, let thought?): "“\(words)” — \(thought)"
      case (let words?, nil): "“\(words)”"
      case (nil, let thought?): thought
      case (nil, nil): nil
      }
    }
    let keyPoints = (try? store.keyPoints(of: item.id))?.points ?? []
    let position = (try? context.database.readingState(of: .item(item.id)))?.position
    let chat: ChatContext
    switch item.kind {
    case .video, .audio:
      let time: Duration? =
        if case .item(_, .time(let span)) = position { span.start } else { nil }
      chat = ChatContext(
        title: item.title, kind: Self.isAudio(item) ? .podcast : .video,
        segments: try attempt { try store.transcript(of: item.id) }?.segments ?? [], at: time,
        chapters: (try? store.outline(of: item.id))?.chapters ?? [], keyPoints: keyPoints, highlights: highlights)
    case .article, .paper, .repository, .book:
      let text = try attempt { try store.fetchedContent(of: item.id) }
      chat = ChatContext(
        title: item.title, passages: text.map { ArticlePassages.of($0, title: item.title) } ?? [],
        at: position?.quote?.text, keyPoints: keyPoints, highlights: highlights)
    }
    return chat.system()
  }

  private static func isAudio(_ item: Item) -> Bool {
    if case .audio = item.kind { true } else { false }
  }

  private static func reason(_ error: any Error) -> String {
    switch error {
    case let error as FetchError: error.reason
    case let error as HostError: JobRun.describe(error)
    default: String(describing: error)
    }
  }
}
