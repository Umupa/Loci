import Foundation
import LociMedia
import LociModel
import LociStore

/// Picks an item's key points once it is ready or when the reader asks, supporting live stage/chunk progress, pause, resume,
/// cancel, and per-chunk checkpoint persistence without triggering full-library or FTS5 refreshes.
actor KeyPointPicker {
  private struct Checkpoint: Codable {
    let choice: KeyPointChoice
    let contentHash: String
    var chunks: [Int: [KeyPoint]]
  }

  private let context: LibraryContext
  private var picking: [EntityID: KeyPointPicking] = [:]
  private var choices: [EntityID: KeyPointChoice] = [:]
  private var work: [EntityID: (task: Task<Void, Never>, generation: Int)] = [:]
  private var generation = 0
  /// Items whose key points were offered to pick since Loci opened.
  private var offered: Set<EntityID> = []

  init(context: LibraryContext) {
    self.context = context
  }

  func picking(_ item: EntityID) -> KeyPointPicking? {
    picking[item]
  }

  func allPicking() -> [EntityID: KeyPointPicking] {
    picking
  }

  /// Picks `item`'s key points with `choice`, stopping a pick under way with another choice.
  func pick(_ item: EntityID, choice: KeyPointChoice) {
    if let running = work[item], choices[item] != choice {
      running.task.cancel()
      work[item] = nil
    }
    start(item, choice: choice)
  }

  /// Starts picking `item`'s key points with `choice`, unless they are being picked already.
  private func start(_ item: EntityID, choice: KeyPointChoice) {
    guard work[item] == nil else { return }
    generation += 1
    let currentGeneration = generation
    choices[item] = choice
    picking[item] = .running(stage: .analyzing, progress: nil, done: nil, total: nil)
    work[item] = (
      Task { await self.pick(item, choice: choice, generation: currentGeneration) },
      currentGeneration
    )
  }

  /// Starts picking `item`'s key points with the remembered choice once it has text to pick from and a model service,
  /// unless they were picked already, are being picked, or were offered before since Loci opened.
  func offer(_ item: EntityID) async {
    guard work[item] == nil, picking[item] == nil, !offered.contains(item),
      let found = try? context.store.item(item), (try? context.store.keyPoints(of: item)) == nil,
      (try? Self.source(of: found, in: context.store)) != nil
    else { return }
    let choice = context.settings.keyPointChoice ?? .standard
    guard (try? await context.models.options().model(preferring: choice.model, for: .tool)) != nil else { return }
    offered.insert(item)
    start(item, choice: choice)
    await context.notify([.itemMedia(item)])
  }

  func pause(_ item: EntityID) async {
    guard case .running(let stage, let progress, let done, let total) = picking[item] else { return }
    work[item]?.task.cancel()
    work[item] = nil
    picking[item] = .paused(stage: stage, progress: progress, done: done, total: total)
    await context.notify([.itemMedia(item)])
  }

  func resume(_ item: EntityID) async {
    guard case .paused = picking[item] else { return }
    let choice = choices[item] ?? (try? context.store.settings().keyPointChoice) ?? .standard
    start(item, choice: choice)
    await context.notify([.itemMedia(item)])
  }

  func cancel(_ item: EntityID) async {
    work[item]?.task.cancel()
    work[item] = nil
    picking[item] = nil
    choices[item] = nil
    try? context.store.removeKeyPointCheckpoints(of: item)
    await context.notify([.itemMedia(item)])
  }

  func close() async {
    let running = work.values.map(\.task)
    for task in running { task.cancel() }
    for task in running { await task.value }
  }

  private func updateState(_ item: EntityID, generation: Int, state: KeyPointPicking) async {
    guard work[item]?.generation == generation, !Task.isCancelled else { return }
    picking[item] = state
    await context.notify([.itemMedia(item)])
  }

  private func saveChunk(
    _ item: EntityID, named name: String, choice: KeyPointChoice, contentHash: String,
    index: Int, points: [KeyPoint]
  ) {
    var checkpoint =
      loadCheckpoint(of: item, named: name, choice: choice, contentHash: contentHash)
      ?? Checkpoint(choice: choice, contentHash: contentHash, chunks: [:])
    checkpoint.chunks[index] = points
    if let data = try? JSONEncoder().encode(checkpoint) {
      _ = try? context.store.saveWork(data, named: name, of: item)
    }
  }

  private func loadCheckpoint(
    of item: EntityID, named name: String, choice: KeyPointChoice, contentHash: String
  ) -> Checkpoint? {
    guard let text = try? context.store.workText(named: name, of: item),
      let saved = try? JSONDecoder().decode(Checkpoint.self, from: Data(text.utf8)),
      saved.choice == choice, saved.contentHash == contentHash
    else { return nil }
    return saved
  }

  private func pick(_ item: EntityID, choice: KeyPointChoice, generation: Int) async {
    await context.notify([.itemMedia(item)])
    do throws(HostError) {
      try await run(item, choice: choice, generation: generation)
      guard work[item]?.generation == generation else { return }
      picking[item] = nil
      work[item] = nil
    } catch {
      guard work[item]?.generation == generation else { return }
      picking[item] = Task.isCancelled ? nil : .failed(JobRun.describe(error))
      work[item] = nil
    }
    await context.notify([.itemMedia(item)])
  }

  private func run(_ item: EntityID, choice: KeyPointChoice, generation: Int) async throws(HostError) {
    let store = context.store
    let found = try attempt { try store.item(item) }
    let source = try attempt { try Self.source(of: found, in: store) }
    guard let work = try await context.modelWork(preferring: choice.model, for: .keyPoints) else {
      throw .invalidRequest("No model service is configured to pick key points.")
    }
    let contentHash = Self.digest(of: source)
    let checkpointName = "keypoints-\(contentHash.prefix(12)).json"
    let saved = loadCheckpoint(of: item, named: checkpointName, choice: choice, contentHash: contentHash)
    let reader = KeyPointReader(language: context.targetLanguage, why: found.why)
    let progress = KeyPointProgress(
      completedChunks: saved?.chunks ?? [:],
      onUpdate: { [weak self] state in
        await self?.updateState(item, generation: generation, state: state)
      },
      onChunkDone: { [weak self] index, points in
        await self?.saveChunk(
          item, named: checkpointName, choice: choice, contentHash: contentHash, index: index, points: points)
      })
    let points = try await work.agent.keyPoints(of: source, count: choice.count, for: reader, progress: progress)
    if Task.isCancelled { return }
    try attempt { try store.save(try KeyPoints(points: points, choice: choice), of: item) }
    try? store.removeWork(named: checkpointName, of: item)
  }

  private static func digest(of source: KeyPointSource) -> String {
    switch source {
    case .transcript(let transcript, let title):
      TranslationCacheKey([title] + transcript.segments.map(\.text)).digest
    case .article(let passages, let title):
      TranslationCacheKey([title] + passages).digest
    }
  }

  private static func source(of item: Item, in store: Store) throws -> KeyPointSource {
    switch item.kind {
    case .video, .audio:
      guard let transcript = try store.transcript(of: item.id), !transcript.segments.isEmpty else {
        throw HostError.invalidRequest("\(item.title) has no transcript yet")
      }
      return .transcript(transcript, title: item.title)
    case .article:
      guard let text = try store.fetchedContent(of: item.id) else {
        throw HostError.invalidRequest("\(item.title) has no text yet")
      }
      return .article(passages: ArticlePassages.of(text, title: item.title), title: item.title)
    case .paper, .repository, .book:
      throw HostError.invalidRequest("Key points are picked for videos, audio and articles")
    }
  }
}
