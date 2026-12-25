import LociMedia
import LociModel

struct TranscriptWriting: TranscriptAgent {
  struct Call: Sendable {
    let prompt: String
    let system: String?
    let temperature: Double?
    let priority: Gate.Priority?

    init(_ prompt: String, system: String? = nil, temperature: Double? = nil, priority: Gate.Priority? = nil) {
      self.prompt = prompt
      self.system = system
      self.temperature = temperature
      self.priority = priority
    }
  }

  var outlinePiece = 200
  var passagePiece = 150
  var tokenBudgetChars = 72_000
  let parallelism: Int
  var author = "agent"
  let askCall: @Sendable (Call) async throws(HostError) -> String
  let streamCall: (@Sendable (Call) -> AsyncThrowingStream<String, any Error>)?

  init(
    outlinePiece: Int = 200, passagePiece: Int = 150, parallelism: Int, author: String = "agent",
    ask: @escaping @Sendable (String) async throws(HostError) -> String
  ) {
    self.outlinePiece = outlinePiece
    self.passagePiece = passagePiece
    self.parallelism = parallelism
    self.author = author
    self.askCall = { call async throws(HostError) in try await ask(call.prompt) }
    self.streamCall = nil
  }

  init(
    outlinePiece: Int = 200, passagePiece: Int = 150, parallelism: Int, author: String = "agent",
    askCall: @escaping @Sendable (Call) async throws(HostError) -> String,
    streamCall: (@Sendable (Call) -> AsyncThrowingStream<String, any Error>)? = nil
  ) {
    self.outlinePiece = outlinePiece
    self.passagePiece = passagePiece
    self.parallelism = parallelism
    self.author = author
    self.askCall = askCall
    self.streamCall = streamCall
  }

  func ask(_ prompt: String) async throws(HostError) -> String {
    try await askCall(Call(prompt))
  }

  func translate(lines: [String], into language: String) async throws(HostError) -> [String] {
    try await translate(
      lines,
      using: TranslationPrompt(
        kind: .transcript, language: language, instructions: TranslationSettings.defaultTranscriptPrompt))
  }

  func translate(passages: [String], into language: String) async throws(HostError) -> [String] {
    try await translate(
      passages,
      using: TranslationPrompt(
        kind: .article, language: language, instructions: TranslationSettings.defaultArticlePrompt))
  }

  func translate(_ input: [String], using prompt: TranslationPrompt) async throws(HostError) -> [String] {
    try await translate(input, using: prompt, foreground: false, onItem: nil)
  }

  func translate(
    _ input: [String], using prompt: TranslationPrompt, foreground: Bool,
    onItem: (@Sendable (Int, String) async -> Void)?
  ) async throws(HostError) -> [String] {
    guard !input.isEmpty else { return [] }
    let priority: Gate.Priority = foreground ? .foreground : .background
    if foreground, let streamCall, let onItem {
      if let streamed = try await tryStreamTranslate(
        input, using: prompt, priority: priority, streamCall: streamCall, onItem: onItem)
      {
        return streamed
      }
    }
    return try await translateBatch(input, using: prompt, priority: priority)
  }

  func extractGlossary(from source: [String], kind: TranslationPrompt.Kind, into language: String)
    async throws(HostError) -> String?
  {
    let request = TranslationPrompt.glossaryRequest(for: source, kind: kind, language: language)
    let call = Call(
      request, system: "Extract a concise glossary and tone note.", temperature: 0.15, priority: .foreground)
    guard let reply = try? await askCall(call) else { return nil }
    let trimmed = reply.trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmed.isEmpty ? nil : String(trimmed.prefix(1600))
  }

  func look(over survey: ArticleSurvey, title: String, into language: String?) async throws(HostError)
    -> ArticleReading
  {
    guard !survey.isEmpty else { return ArticleReading() }
    let call = Call(
      TidyPrompt.request(for: survey, title: title, into: language), system: TidyPrompt.systemMessage,
      temperature: 0.1, priority: .foreground)
    return try await answerCall(call, piece: 1, of: 1) { reply throws(TranscriptAnswerError) in
      try TidyPrompt.reading(in: reply)
    }
  }

  func outline(_ transcript: Transcript, title: String) async throws(HostError) -> Outline {
    let pieces = outlinePieces(of: transcript.segments)
    var results: [[Outline.Chapter]] = Array(repeating: [], count: pieces.count)
    let write = { @Sendable (number: Int, piece: [Transcript.Segment]) async throws(HostError) -> Outline in
      let prompt = TranscriptPrompts.outline(of: piece, title: title, piece: number + 1, of: pieces.count)
      let call = Call(prompt, temperature: 0.15, priority: .background)
      return try await answerCall(call, piece: number + 1, of: pieces.count) { reply throws(TranscriptAnswerError) in
        try TranscriptAnswers.outline(in: reply, from: piece.first?.start ?? .zero, to: piece.last?.end ?? .zero)
      }
    }
    try await Batches.runUnordered(pieces, parallelism: parallelism, work: write) {
      (index: Int, found: Outline) async throws(HostError) in
      results[index] = found.chapters
    }
    var chapters: [Outline.Chapter] = []
    for group in results {
      for chapter in group
      where chapter.title != chapters.last?.title && chapter.start >= (chapters.last?.start ?? .zero) {
        chapters.append(chapter)
      }
    }
    return try attempt { try Outline(chapters: chapters) }
  }

  private func outlinePieces(of segments: [Transcript.Segment]) -> [[Transcript.Segment]] {
    let totalChars = segments.reduce(0) { $0 + $1.text.count + 20 }
    if totalChars <= tokenBudgetChars && outlinePiece == 200 {
      return segments.isEmpty ? [] : [segments]
    }
    if outlinePiece != 200 {
      return Batches.pieces(of: segments, size: outlinePiece)
    }
    var chunks: [[Transcript.Segment]] = []
    var current: [Transcript.Segment] = []
    var chars = 0
    for segment in segments {
      let cost = segment.text.count + 20
      if !current.isEmpty, chars + cost > tokenBudgetChars {
        chunks.append(current)
        current = []
        chars = 0
      }
      current.append(segment)
      chars += cost
    }
    if !current.isEmpty { chunks.append(current) }
    return chunks
  }

  private func tryStreamTranslate(
    _ input: [String], using prompt: TranslationPrompt, priority: Gate.Priority,
    streamCall: @Sendable (Call) -> AsyncThrowingStream<String, any Error>,
    onItem: @escaping @Sendable (Int, String) async -> Void
  ) async throws(HostError) -> [String]? {
    let call = Call(
      prompt.request(for: input, streaming: true), system: prompt.systemMessage, temperature: 0.15,
      priority: priority)
    var buffer = ""
    var full = ""
    var collected: [Int: String] = [:]
    do {
      for try await delta in streamCall(call) {
        if Task.isCancelled { throw HostError.invalidRequest("The request was cancelled.") }
        full += delta
        buffer += delta
        while let newline = buffer.firstIndex(of: "\n") {
          let line = String(buffer[..<newline])
          buffer.removeSubrange(...newline)
          if let parsed = TranscriptAnswers.indexedLine(from: line, count: input.count),
            collected[parsed.index] == nil
          {
            collected[parsed.index] = parsed.text
            await onItem(parsed.index, parsed.text)
          }
        }
      }
      if !buffer.isEmpty, let parsed = TranscriptAnswers.indexedLine(from: buffer, count: input.count),
        collected[parsed.index] == nil
      {
        collected[parsed.index] = parsed.text
        await onItem(parsed.index, parsed.text)
      }
    } catch let error as HostError {
      throw error
    } catch {
      return nil
    }
    if collected.count == input.count {
      return (0..<input.count).compactMap { collected[$0] }
    }
    if let parsed = try? TranscriptAnswers.lines(in: full, count: input.count) {
      for (index, text) in parsed.enumerated() where collected[index] == nil {
        await onItem(index, text)
      }
      return parsed
    }
    if let partial = TranscriptAnswers.partialIndexedLines(in: full, count: input.count) {
      for (index, text) in partial where collected[index] == nil {
        collected[index] = text
        await onItem(index, text)
      }
    }
    if !collected.isEmpty, collected.count < input.count {
      return try await patchMissing(input, collected: collected, using: prompt, priority: priority, onItem: onItem)
    }
    return nil
  }

  private func translateBatch(
    _ input: [String], using prompt: TranslationPrompt, priority: Gate.Priority
  ) async throws(HostError) -> [String] {
    let call = Call(prompt.request(for: input), system: prompt.systemMessage, temperature: 0.15, priority: priority)
    var problem = ""
    for attemptIndex in 0..<2 {
      if Task.isCancelled { throw .invalidRequest("The request was cancelled.") }
      let reply = try await askCall(call)
      var collected: [Int: String]
      do throws(TranscriptAnswerError) {
        let lines = try TranscriptAnswers.lines(in: reply, count: input.count)
        collected = Dictionary(uniqueKeysWithValues: lines.enumerated().map { ($0.offset, $0.element) })
      } catch {
        problem = error.reason
        collected = TranscriptAnswers.partialIndexedLines(in: reply, count: input.count) ?? [:]
      }
      let untranslated = TranscriptAnswers.untranslated(collected, of: input)
      if !untranslated.isEmpty { problem = "\(untranslated.count) of \(input.count) came back untranslated" }
      for index in untranslated { collected[index] = nil }
      if collected.count == input.count { return (0..<input.count).compactMap { collected[$0] } }
      if attemptIndex == 0, !collected.isEmpty {
        return try await patchMissing(input, collected: collected, using: prompt, priority: priority, onItem: nil)
      }
    }
    throw .invalidRequest("The \(author)'s answer could not be used: \(problem)")
  }

  private func patchMissing(
    _ input: [String], collected: [Int: String], using prompt: TranslationPrompt, priority: Gate.Priority,
    onItem: (@Sendable (Int, String) async -> Void)?
  ) async throws(HostError) -> [String] {
    var merged = collected
    let missingIndices = (0..<input.count).filter { merged[$0] == nil }
    let missingInputs = missingIndices.map { input[$0] }
    let patchCall = Call(
      prompt.request(for: missingInputs), system: prompt.systemMessage, temperature: 0.15, priority: priority)
    var asked = 0
    let patched = try await answerCall(patchCall, piece: 1, of: 1) { reply throws(TranscriptAnswerError) in
      let lines = try TranscriptAnswers.lines(in: reply, count: missingInputs.count)
      let numbered = Dictionary(uniqueKeysWithValues: lines.enumerated().map { ($0.offset, $0.element) })
      let untranslated = TranscriptAnswers.untranslated(numbered, of: missingInputs)
      asked += 1
      guard untranslated.isEmpty || (asked > 1 && TranscriptAnswers.meansIt(untranslated, of: missingInputs.count))
      else {
        throw TranscriptAnswerError("\(untranslated.count) of \(missingInputs.count) came back untranslated")
      }
      return lines
    }
    for (offset, originalIndex) in missingIndices.enumerated() {
      merged[originalIndex] = patched[offset]
      await onItem?(originalIndex, patched[offset])
    }
    return (0..<input.count).compactMap { merged[$0] }
  }

  func answer<Value>(
    _ prompt: String, piece: Int, of pieces: Int, reading: (String) throws(TranscriptAnswerError) -> Value
  ) async throws(HostError) -> Value {
    try await answerCall(Call(prompt), piece: piece, of: pieces, reading: reading)
  }

  func answerCall<Value>(
    _ call: Call, piece: Int, of pieces: Int, reading: (String) throws(TranscriptAnswerError) -> Value
  ) async throws(HostError) -> Value {
    var problem = ""
    for _ in 0..<2 {
      if Task.isCancelled { throw .invalidRequest("The request was cancelled.") }
      let reply = try await askCall(call)
      do throws(TranscriptAnswerError) {
        return try reading(reply)
      } catch {
        problem = error.reason
      }
    }
    let place = pieces > 1 ? " (part \(piece) of \(pieces))" : ""
    throw .invalidRequest("The \(author)'s answer\(place) could not be used: \(problem)")
  }
}
