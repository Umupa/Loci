import Foundation
import LociMedia
import LociModel
import LociStore

extension JobRun {
  private struct TidyCheckpoint: Codable {
    let sourceHash: String
    var completed: [Int: String?]
  }

  /// Tidies the article a piece at a time with 0ms deterministic pre-cleaning, placeholder protection,
  /// unordered concurrency, per-piece checkpointing, and lossless migration of translations, key points, and notes.
  func tidyArticle(_ found: Item) async throws(StageStop) {
    guard found.kind == .article else { return }
    let store = context.store
    guard let rawText = try stored({ try store.fetchedContent(of: item) }) else {
      throw .failed("The article has no text to tidy.")
    }
    let cleaned = ArticlePreCleaner.clean(rawText)
    let pieces = ArticleTidying.pieces(of: cleaned, size: 3500)
    let work = try await writer(nil, for: .tidying)
    let title = found.title
    let sourceHash = TranslationCacheKey([cleaned]).digest
    let checkpointName = "tidy-\(sourceHash.prefix(12)).json"
    var completed = loadTidyCheckpoint(named: checkpointName, sourceHash: sourceHash, count: pieces.count)
    let total = pieces.count

    await queue.progress(
      item, stage: .tidy, Fraction(Double(completed.count) / Double(max(1, total))),
      step: .init(done: completed.count, total: total))

    let pendingIndices = (0..<total).filter { completed[$0] == nil }
    let pendingPieces: [(index: Int, piece: String, isEdge: Bool)] = pendingIndices.map { idx in
      (idx, pieces[idx], idx == 0 || idx == total - 1)
    }

    let tidy = {
      @Sendable (_: Int, entry: (index: Int, piece: String, isEdge: Bool))
        async throws(StageStop) -> (Int, String?) in
      let protected = ArticlePreCleaner.protect(entry.piece)
      var feedback: String?
      for _ in 0..<2 {
        if Task.isCancelled { return (entry.index, nil) }
        let reply: String
        do throws(HostError) {
          reply = try await work.agent.tidy(protected.text, title: title, feedback: feedback)
        } catch {
          throw .failed(Self.describe(error))
        }
        let restored = protected.restore(reply)
        if let problem = ArticleTidying.problem(tidying: entry.piece, into: restored, isEdge: entry.isEdge) {
          feedback = problem.reason
          continue
        }
        return (entry.index, restored)
      }
      return (entry.index, nil)
    }

    try await Batches.runUnordered(pendingPieces, parallelism: work.parallelism, work: tidy) {
      _, result async throws(StageStop) in
      if Task.isCancelled { return }
      completed[result.0] = result.1
      saveTidyCheckpoint(TidyCheckpoint(sourceHash: sourceHash, completed: completed), named: checkpointName)
      let done = completed.count
      await queue.progress(
        item, stage: .tidy, Fraction(Double(done) / Double(max(1, total))), step: .init(done: done, total: total))
    }

    if Task.isCancelled { return }
    let tidiedPieces: [String?] = (0..<total).map { completed[$0] ?? nil }
    let preCleanedChanged = cleaned != rawText
    guard tidiedPieces.contains(where: { $0 != nil }) || preCleanedChanged else { throw .failed(Self.untidied) }
    let markdown =
      zip(pieces, tidiedPieces).map { original, tidied in
        (tidied ?? original).trimmingCharacters(in: .whitespacesAndNewlines)
      }.filter { !$0.isEmpty }.joined(separator: "\n\n") + "\n"
    let now = context.now()
    try stored {
      let existingTranslations = try store.articleTranslations(of: item)
      let migratedTranslations = Self.migrateTranslations(
        existingTranslations, to: markdown, title: title)
      let keyPoints = try store.keyPoints(of: item)
      try store.replaceArticleText(markdown, of: item, keepingTranslations: migratedTranslations)
      if let keyPoints { try Self.move(keyPoints, to: markdown, title: title, of: item, in: store) }
      try Self.migrateNotes(of: item, to: markdown, in: store, at: now)
    }
    try? store.removeWork(named: checkpointName, of: item)
  }

  static let untidied = "No piece of the article could be tidied without losing some of it."

  private func loadTidyCheckpoint(named name: String, sourceHash: String, count: Int) -> [Int: String?] {
    guard let text = try? context.store.workText(named: name, of: item),
      let saved = try? JSONDecoder().decode(TidyCheckpoint.self, from: Data(text.utf8)),
      saved.sourceHash == sourceHash
    else { return [:] }
    return saved.completed.filter { (0..<count).contains($0.key) }
  }

  private func saveTidyCheckpoint(_ checkpoint: TidyCheckpoint, named name: String) {
    guard let data = try? JSONEncoder().encode(checkpoint) else { return }
    _ = try? context.store.saveWork(data, named: name, of: item)
  }

  private static func migrateTranslations(
    _ existing: [ArticleTranslation], to tidied: String, title: String
  ) -> [ArticleTranslation] {
    guard !existing.isEmpty else { return [] }
    let newPassages = ArticlePassages.of(tidied, title: title)
    guard !newPassages.isEmpty else { return [] }
    return existing.compactMap { translation in
      let oldSources = translation.passages.map(\.source)
      let matched = ArticleTidying.passages(oldSources, in: newPassages, minimumSimilarity: 0.92)
      var byNewSource: [String: String] = [:]
      for (oldPassage, newSource) in zip(translation.passages, matched) {
        if let newSource, byNewSource[newSource] == nil {
          byNewSource[newSource] = oldPassage.text
        }
      }
      let kept = newPassages.compactMap { source in
        byNewSource[source].map { ArticleTranslation.Passage(source: source, text: $0) }
      }
      guard !kept.isEmpty else { return nil }
      return try? ArticleTranslation(language: translation.language, passages: kept)
    }
  }

  /// The key points on their passages in the tidied text, numbered as it counts them; those whose passage is
  /// gone are let go.
  private static func move(
    _ keyPoints: KeyPoints, to tidied: String, title: String, of item: EntityID, in store: Store
  ) throws {
    let passages = ArticlePassages.of(tidied, title: title)
    let old = keyPoints.points.map { $0.passage?.text ?? "" }
    let found = ArticleTidying.passages(old, in: passages)
    var moved: [KeyPoint] = []
    for (point, passage) in zip(keyPoints.points, found) {
      guard point.passage != nil, let passage, let index = passages.firstIndex(of: passage) else { continue }
      guard (moved.last?.passage?.number ?? 0) < index + 1 else { continue }
      moved.append(
        try KeyPoint(
          place: .passage(try .init(number: index + 1, text: passage)), title: point.title, reason: point.reason))
    }
    if moved.isEmpty {
      try store.removeKeyPoints(of: item)
    } else {
      try store.save(try KeyPoints(points: moved, choice: keyPoints.choice), of: item)
    }
  }

  /// Relocates user highlights whose exact quote shifted slightly during tidying so they do not become orphans.
  private static func migrateNotes(of item: EntityID, to tidied: String, in store: Store, at now: Timestamp) throws {
    let notes = store.notes(on: .item(item)).value
    for note in notes {
      guard case .item(let target, .quote(let quote)) = note.locator, target == item else { continue }
      guard let relocated = ArticleTidying.relocate(quote, in: tidied) else { continue }
      let updated = try Note(
        id: note.id, locator: .item(item, .quote(relocated)), excerpt: relocated.text,
        pictures: note.pictures, thought: note.thought, savedAt: now)
      try store.append(.saved(updated), on: .item(item))
    }
  }
}
