import Foundation
import LociMedia
import LociModel
import LociStore

/// One item's job, run stage after stage until it is done, waits for something, fails or is paused.
/// Each stage first looks at what the files already hold, so running a stage twice does no harm.
struct JobRun: Sendable {
  let item: EntityID
  let context: LibraryContext
  let queue: JobQueue

  /// Runs from `first` on. The stages left are read again after each one, since resolving or reading a link
  /// can find it is something else than its address told.
  func run(from first: Job.Stage) async {
    guard var current = try? context.store.item(item) else {
      await queue.forget(item)
      return
    }
    var page: ArticlePage?
    var last = first
    var next = Self.stage(in: stages(of: current, from: first), from: first, after: false)
    while let stage = next {
      if Task.isCancelled { return }
      if !Self.isGated(stage) {
        await queue.report(item, stage: stage, state: .running(progress: nil))
      }
      do throws(StageStop) {
        try await perform(stage, page: &page)
      } catch {
        if Task.isCancelled { return }
        switch error {
        case .wait(let need): await queue.report(item, stage: stage, state: .waiting(need))
        case .fail(let failure): await queue.report(item, stage: stage, state: .failed(failure))
        }
        return
      }
      if Task.isCancelled { return }
      if stage == .translate {
        await context.notify([.translation(item)])
      } else if stage == .outline || stage == .diarize {
        await context.notify([.itemMedia(item)])
      } else {
        await context.notify([.item(item)])
      }
      last = stage
      guard let now = try? context.store.item(item) else { break }
      current = now
      next = Self.stage(in: stages(of: current, from: first), from: stage, after: true)
    }
    await queue.report(item, stage: last, state: .done)
  }

  /// Tidying is a job of its own, asked for after the text is in.
  private func stages(of item: Item, from first: Job.Stage) -> [Job.Stage] {
    first == .tidy ? [.tidy] : Job.Stage.all(for: item, choice: context.choice(of: item.id))
  }

  /// The stage of `stages` at `stage`, or the one after it. A stage the item no longer goes through, such
  /// as reading an article that turned out to be a video, is placed by the order stages are declared in.
  static func stage(in stages: [Job.Stage], from stage: Job.Stage, after: Bool) -> Job.Stage? {
    if let index = stages.firstIndex(of: stage) {
      let next = after ? index + 1 : index
      return stages.indices.contains(next) ? stages[next] : nil
    }
    let order = Job.Stage.allCases
    let start = order.firstIndex(of: stage) ?? 0
    return stages.first { (order.firstIndex(of: $0) ?? 0) > start }
  }

  private func perform(_ stage: Job.Stage, page: inout ArticlePage?) async throws(StageStop) {
    let current = try stored { try context.store.item(item) }
    switch stage {
    case .resolve: try await resolve(current)
    case .fetchPage: page = try await fetchPage(current)
    case .extract: try await extract(current, page: page)
    case .findCover:
      try await findCover(current, page: page)
      page = nil
    case .download: try await download(current)
    case .transcribe: try await transcribe(current)
    case .diarize: await diarize(current)
    case .translate:
      if current.kind == .article { try await translateArticle(current) } else { try await translate(current) }
    case .outline: try await outline(current)
    case .tidy: try await tidyArticle(current)
    }
  }

  private static func isGated(_ stage: Job.Stage) -> Bool {
    stage == .download || stage == .transcribe || stage == .diarize
  }

  /// Runs `body` once `gate` lets it through, showing the job as queued only when the gate is already full.
  func inTurn<Value: Sendable>(
    _ gate: Gate, at stage: Job.Stage, priority: Gate.Priority = .background,
    _ body: () async throws(StageStop) -> Value
  ) async throws(StageStop) -> Value {
    let hasRoom = await gate.hasRoom
    if !hasRoom {
      await queue.report(item, stage: stage, state: .queued)
    }
    do {
      return try await gate.through(priority: priority) {
        await queue.report(item, stage: stage, state: .running(progress: nil))
        return try await body()
      }
    } catch let error as StageStop {
      throw error
    } catch is CancellationError {
      throw .failed("The job was cancelled.", nil)
    } catch {
      throw .failed(String(describing: error))
    }
  }

  func progress(_ stage: Job.Stage) -> @Sendable (Fraction?) -> Void {
    { [queue, item] share in Task { await queue.progress(item, stage: stage, share) } }
  }

  /// How far a download has got, with its bytes.
  func downloadProgress() -> @Sendable (Fraction?, Job.Amount?) -> Void {
    { [queue, item] share, amount in Task { await queue.progress(item, stage: .download, share, amount: amount) } }
  }

  /// The first stage whose file is missing, for an item that has no job.
  static func firstStage(of item: Item, in store: Store) throws -> Job.Stage? {
    let choice = try store.importChoice(of: item.id)
    for stage in Job.Stage.all(for: item, choice: choice) where try !isFinished(stage, of: item, in: store) {
      return stage
    }
    return nil
  }

  static func isFinished(_ stage: Job.Stage, of item: Item, in store: Store) throws -> Bool {
    switch stage {
    case .resolve:
      return try store.mediaFile(of: item.id) != nil || store.workFile(named: info, of: item.id) != nil
        || store.transcript(of: item.id) != nil
    case .fetchPage, .findCover:
      return try store.fetchedContent(of: item.id) != nil
    case .download:
      return try store.mediaFile(of: item.id) != nil
    case .extract:
      return item.kind == .paper ? (try? store.pdf(of: item.id)) != nil : try store.fetchedContent(of: item.id) != nil
    case .transcribe:
      return try store.transcript(of: item.id) != nil
    case .diarize:
      guard let transcript = try store.transcript(of: item.id), !transcript.segments.isEmpty else { return true }
      return !transcript.speakers.isEmpty
    case .translate:
      if item.kind == .article {
        guard let target = try store.importChoice(of: item.id)?.translation?.language,
          let text = try store.fetchedContent(of: item.id)
        else { return true }
        if let original = item.language, Self.primary(original) == Self.primary(target) { return true }
        let translated = try store.articleTranslation(of: item.id, into: target)?.bySource ?? [:]
        return ArticlePassages.translatable(text, title: item.title)
          .filter { ArticlePassages.needsTranslation($0, into: target) }
          .allSatisfy { translated[$0] != nil }
      }
      guard let transcript = try store.transcript(of: item.id), !transcript.segments.isEmpty else { return true }
      return try store.translations(of: item.id).contains { $0.fits(transcript) }
    case .outline:
      guard let transcript = try store.transcript(of: item.id), !transcript.segments.isEmpty else { return true }
      return try store.outline(of: item.id) != nil
    case .tidy:
      return true
    }
  }
}
