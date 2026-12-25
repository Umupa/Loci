import Foundation
import LociMedia
import LociModel
import LociStore

extension JobRun {
  /// Tidies the article: what needs no model first, then one question to a model about which blocks to drop and how
  /// headings nest. The text itself is never sent back, so a long article takes no longer than a short one.
  func tidyArticle(_ found: Item) async throws(StageStop) {
    guard found.kind == .article else { return }
    guard let text = try stored({ try context.store.fetchedContent(of: item) }) else {
      throw .failed("The article has no text to tidy.")
    }
    let survey = ArticleSurvey(ArticlePreCleaner.clean(text))
    let work = try await writer(nil, for: .tidying)
    let reading: ArticleReading
    do throws(HostError) {
      reading = try await work.agent.look(over: survey, title: found.title, into: nil)
    } catch {
      throw .failed(Self.describe(error))
    }
    if Task.isCancelled { return }
    try replaceText(of: found, with: survey.applying(reading.edits))
  }

  /// Puts `markdown` in place of the article's text, keeping the translation, key points and highlights that still
  /// find their passages in it.
  func replaceText(of found: Item, with markdown: String) throws(StageStop) {
    let store = context.store
    let title = found.title
    let now = context.now()
    try stored {
      guard try store.fetchedContent(of: item) != markdown else { return }
      let translations = Self.migrateTranslations(try store.articleTranslations(of: item), to: markdown, title: title)
      let keyPoints = try store.keyPoints(of: item)
      try store.replaceArticleText(markdown, of: item, keepingTranslations: translations)
      if let keyPoints { try Self.move(keyPoints, to: markdown, title: title, of: item, in: store) }
      try Self.migrateNotes(of: item, to: markdown, in: store, at: now)
    }
  }

  private static func migrateTranslations(
    _ existing: [ArticleTranslation], to tidied: String, title: String
  ) -> [ArticleTranslation] {
    guard !existing.isEmpty else { return [] }
    let newPassages = ArticlePassages.translatable(tidied, title: title)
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
