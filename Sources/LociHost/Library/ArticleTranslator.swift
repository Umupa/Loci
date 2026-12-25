import LociMedia
import LociModel
import LociStore

extension JobRun {
  private static let articleBatch = 20
  private static let firstArticleBatch = 3
  /// Few enough that even a slow model answers in some seconds, so passages keep arriving.
  private static let articleBatchCharacters = 1_200

  /// Bounded patience for whole-article survey/tidying after the `t=0` first-screen micro-batch finishes:
  /// fast models finish concurrently during the micro-batch, while slow models never stall body translation.
  private static let lookPatience = Duration.milliseconds(1200)

  /// Translates the article passage by passage with sub-second first-screen streaming, tidying it concurrently:
  /// the first visible micro-batch fires at `t=0` without waiting on `ArticleSurvey`, while the whole-article look
  /// runs in parallel to drop web chrome and extract consistent terminology for subsequent batches.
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
    var start = ArticleDraft(text: cleaned, title: found.title, translation: before, language: language)
    guard !start.missing.isEmpty else { return }

    let work = try await writer(choice.model, for: .translation)
    if tidies { try await tidy(found, into: cleaned) }
    let prompt = work.prompt(.article, language: language)

    if !work.settings.smart {
      let cachedHits = await work.cached(start.missing, using: prompt)
      if !cachedHits.isEmpty {
        start.translated.merge(cachedHits) { _, new in new }
        try await keep(Array(cachedHits), in: start)
      }
      if start.missing.isEmpty && !tidies { return }
    } else {
      let firstCandidates = Array(start.missing.prefix(Self.firstArticleBatch))
      let cachedFirst = await work.cached(firstCandidates, using: prompt)
      if !cachedFirst.isEmpty {
        start.translated.merge(cachedFirst) { _, new in new }
        try await keep(Array(cachedFirst), in: start)
      }
    }

    let batches = Self.batches(of: start.missing)
    let looks = tidies || (work.settings.smart && batches.count > 1)
    let title = found.title
    let look = Task { () -> (survey: ArticleSurvey, reading: ArticleReading)? in
      guard looks else { return nil }
      let survey = ArticleSurvey(cleaned)
      guard let reading = try? await work.agent.look(over: survey, title: title, into: language) else {
        return nil
      }
      return (survey, reading)
    }
    defer { look.cancel() }

    if let first = batches.first {
      let state = ArticleDraftState(draft: start)
      let flusher = makeArticleFlusher(state: state)
      let firstLines: [String]
      do throws(HostError) {
        firstLines = try await work.translate(first, using: prompt, foreground: true) { index, translated in
          guard first.indices.contains(index) else { return }
          await flusher.emit(first[index], translated)
        }
      } catch {
        try? await flusher.drain()
        throw .failed(Self.describe(error))
      }
      await flusher.emit(Array(zip(first, firstLines)))
      try await flusher.drain()
      start = await state.snapshot()
    }

    let early = looks ? (await look.value(within: Self.lookPatience) ?? nil) : nil
    if Task.isCancelled { return }
    if tidies, let early { try await tidy(found, into: early.survey.applying(early.reading.edits)) }
    let glossary = work.settings.smart ? early?.reading.glossary : nil
    try await translateMissing(of: found, into: language, using: prompt.with(glossary: glossary), work: work)

    guard tidies, early == nil, let late = await look.value, !Task.isCancelled else { return }
    try await tidy(found, into: late.survey.applying(late.reading.edits))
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
    var draft = try stored {
      ArticleDraft(
        text: try context.store.fetchedContent(of: item) ?? "", title: found.title,
        translation: try context.store.articleTranslation(of: item, into: language), language: language)
    }
    guard !draft.missing.isEmpty else { return }
    let cachedHits = await work.cached(draft.missing, using: prompt)
    if !cachedHits.isEmpty {
      draft.translated.merge(cachedHits) { _, new in new }
      try await keep(Array(cachedHits), in: draft)
    }
    let remainingBatches = Self.batches(of: draft.missing, leading: false)
    guard !remainingBatches.isEmpty else { return }
    try await translate(remainingBatches, of: draft, using: prompt, work: work)
  }

  private func translate(
    _ batches: [[String]], of draft: ArticleDraft, using prompt: TranslationPrompt, work: TranscriptWork
  ) async throws(StageStop) {
    let state = ArticleDraftState(draft: draft)
    let flusher = makeArticleFlusher(state: state)
    let entries = batches.map { batch in
      let start = batch.first.flatMap(draft.passages.firstIndex(of:)) ?? 0
      return (batch: batch, previous: Array(draft.passages[..<start].suffix(2)))
    }
    var patience = Patience()
    do throws(StageStop) {
      try await Batches.runUnordered(entries, parallelism: work.parallelism) {
        @Sendable (_: Int, entry: (batch: [String], previous: [String])) async throws(StageStop) -> PartialAnswer in
        let batch = entry.batch
        return await work.translateInParts(batch, using: prompt.with(previous: entry.previous)) { offset, text in
          guard batch.indices.contains(offset) else { return }
          await flusher.emit(batch[offset], text)
        }
      } keep: { index, answer async throws(StageStop) in
        let lines = answer.lines.compactMap { offset, value -> (String, String)? in
          guard batches[index].indices.contains(offset) else { return nil }
          return (batches[index][offset], value)
        }
        await flusher.emit(lines)
        try patience.note(answer)
      }
    } catch {
      try? await flusher.drain()
      throw error
    }
    try await flusher.drain()
    if let reason = patience.reason, !Task.isCancelled { throw .failed(reason) }
  }

  private func makeArticleFlusher(state: ArticleDraftState) -> ProgressiveFlusher<String> {
    let targetItem = item
    let context = context
    let queue = queue
    return ProgressiveFlusher<String> { pairs async throws(StageStop) in
      if Task.isCancelled || pairs.isEmpty { return }
      let kept = await state.merge(pairs)
      let translation: ArticleTranslation
      do {
        translation = try kept.translation()
      } catch {
        throw .failed(Self.describe(HostError(error)))
      }
      do {
        try context.store.save(translation, of: targetItem)
      } catch {
        throw .failed(Self.describe(HostError(error)))
      }
      let step = Job.WorkStep(done: kept.doneCount, total: kept.passages.count)
      await queue.progress(
        targetItem, stage: .translate, Fraction(Double(step.done) / Double(max(1, step.total))), step: step)
      await context.notify([.translation(targetItem)])
    }
  }

  /// Writes down the passages that came back and says how far the translation has got.
  private func keep(_ lines: [(String, String)], in draft: ArticleDraft) async throws(StageStop) {
    if Task.isCancelled || lines.isEmpty { return }
    var draft = draft
    draft.translated.merge(lines) { _, new in new }
    let kept = draft
    try stored { try context.store.save(try kept.translation(), of: item) }
    let step = Job.WorkStep(done: kept.doneCount, total: kept.passages.count)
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

private actor ArticleDraftState {
  private var draft: ArticleDraft

  init(draft: ArticleDraft) {
    self.draft = draft
  }

  func merge(_ lines: [(String, String)]) -> ArticleDraft {
    draft.translated.merge(lines) { _, new in new }
    return draft
  }

  func snapshot() -> ArticleDraft {
    draft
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
  var doneCount: Int { passages.count { translated[$0] != nil } }

  func translation() throws -> ArticleTranslation {
    try ArticleTranslation(
      language: language,
      passages: all.compactMap { source in translated[source].map { .init(source: source, text: $0) } })
  }
}
