import LociMedia
import LociModel
import LociStore

extension JobRun {
  private static let articleBatch = 20
  private static let firstArticleBatch = 3
  /// Few enough that even a slow model answers in some seconds, so passages keep arriving.
  private static let articleBatchCharacters = 1_200

  /// How long the rest of the article waits for what a look over all of it finds. Some models take their time over
  /// it; the article is then translated meanwhile, and tidied once they are done.
  private static let lookPatience = Duration.seconds(4)

  /// Translates the article passage by passage, tidying it on the way: while the first passages are translated, one
  /// look over the whole article finds both what the web site left in it and the terms to keep to, so the reader
  /// gets a clean article for no more requests than the translation takes.
  func translateArticle(_ found: Item) async throws(StageStop) {
    guard let choice = context.choice(of: item)?.translation else { return }
    let language = choice.language
    if let original = found.language, Self.primary(original) == Self.primary(language) { return }
    let before = try stored { try context.store.articleTranslation(of: item, into: language) }
    guard let text = try stored({ try context.store.fetchedContent(of: item) }) else {
      throw .failed("The article has no text to translate.")
    }
    let tidies = before == nil && found.source != nil
    let cleaned = tidies ? ArticlePreCleaner.clean(text) : text
    let start = ArticleDraft(text: cleaned, title: found.title, translation: before, language: language)
    let batches = Self.batches(of: start.missing)
    guard let first = batches.first else { return }

    let work = try await writer(choice.model, for: .translation)
    if tidies { try await tidy(found, into: cleaned) }
    let looks = tidies || (work.settings.smart && batches.count > 1)
    let survey = ArticleSurvey(cleaned)
    let look = Task { () -> ArticleReading? in
      looks ? try? await work.agent.look(over: survey, title: found.title, into: language) : nil
    }
    defer { look.cancel() }

    let prompt = work.prompt(.article, language: language)
    let firstLines: [String]
    do throws(HostError) {
      firstLines = try await work.translate(first, using: prompt, foreground: true)
    } catch {
      throw .failed(Self.describe(error))
    }
    try await keep(Array(zip(first, firstLines)), in: start)

    let early = await look.value(within: Self.lookPatience) ?? nil
    if Task.isCancelled { return }
    if tidies, let early { try await tidy(found, into: survey.applying(early.edits)) }
    let glossary = work.settings.smart ? early?.glossary : nil
    try await translateMissing(of: found, into: language, using: prompt.with(glossary: glossary), work: work)

    guard tidies, early == nil, let late = await look.value, !Task.isCancelled else { return }
    try await tidy(found, into: survey.applying(late.edits))
    try await translateMissing(of: found, into: language, using: prompt, work: work)
  }

  private func tidy(_ found: Item, into markdown: String) async throws(StageStop) {
    guard try stored({ try context.store.fetchedContent(of: item) }) != markdown else { return }
    try replaceText(of: found, with: markdown)
    await context.notify([.item(item)])
  }

  /// Translates every passage of the article as it now stands that has no translation yet.
  private func translateMissing(
    of found: Item, into language: String, using prompt: TranslationPrompt, work: TranscriptWork
  ) async throws(StageStop) {
    let draft = try stored {
      ArticleDraft(
        text: try context.store.fetchedContent(of: item) ?? "", title: found.title,
        translation: try context.store.articleTranslation(of: item, into: language), language: language)
    }
    try await translate(Self.batches(of: draft.missing, leading: false), of: draft, using: prompt, work: work)
  }

  private func translate(
    _ batches: [[String]], of draft: ArticleDraft, using prompt: TranslationPrompt, work: TranscriptWork
  ) async throws(StageStop) {
    var draft = draft
    let entries = batches.map { batch in
      let start = batch.first.flatMap(draft.passages.firstIndex(of:)) ?? 0
      return (batch: batch, previous: Array(draft.passages[..<start].suffix(2)))
    }
    var patience = Patience()
    try await Batches.runUnordered(entries, parallelism: work.parallelism) {
      @Sendable (_: Int, entry: (batch: [String], previous: [String])) async throws(StageStop) -> PartialAnswer in
      await work.translateInParts(entry.batch, using: prompt.with(previous: entry.previous))
    } keep: { index, answer async throws(StageStop) in
      let lines = answer.lines.map { (batches[index][$0.key], $0.value) }
      draft.translated.merge(lines) { _, new in new }
      try await keep(lines, in: draft)
      try patience.note(answer)
    }
    if let reason = patience.reason, !Task.isCancelled { throw .failed(reason) }
  }

  /// Writes down the passages that came back and says how far the translation has got.
  private func keep(_ lines: [(String, String)], in draft: ArticleDraft) async throws(StageStop) {
    if Task.isCancelled || lines.isEmpty { return }
    var draft = draft
    draft.translated.merge(lines) { _, new in new }
    let kept = draft
    try stored { try context.store.save(try kept.translation(), of: item) }
    let step = Job.WorkStep(done: kept.passages.count - kept.missing.count, total: kept.passages.count)
    await queue.progress(
      item, stage: .translate, Fraction(Double(step.done) / Double(max(1, step.total))), step: step)
    await context.notify([.translation(item)])
  }

  private static func batches(of passages: [String], leading: Bool = true) -> [[String]] {
    Batches.pieces(
      of: passages, first: leading ? firstArticleBatch : articleBatch, size: articleBatch,
      characters: articleBatchCharacters)
  }
}

/// An article's passages and the translations they have so far.
private struct ArticleDraft: Sendable {
  let language: String
  private let all: [String]
  /// The passages in another language than the reader's, each once.
  let passages: [String]
  var translated: [String: String]

  init(text: String, title: String, translation: ArticleTranslation?, language: String) {
    self.language = language
    all = ArticlePassages.translatable(text, title: title)
    passages = all.filter { ArticlePassages.needsTranslation($0, into: language) }
    translated = translation?.bySource ?? [:]
  }

  var missing: [String] { passages.filter { translated[$0] == nil } }

  func translation() throws -> ArticleTranslation {
    try ArticleTranslation(
      language: language,
      passages: all.compactMap { source in translated[source].map { .init(source: source, text: $0) } })
  }
}
