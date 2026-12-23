import LociMedia
import LociModel
import LociStore

extension JobRun {
  private static let articleBatch = 20
  private static let firstArticleBatch = 3

  func translateArticle(_ found: Item) async throws(StageStop) {
    guard let choice = context.choice(of: item)?.translation else { return }
    let language = choice.language
    if let original = found.language, Self.primary(original) == Self.primary(language) { return }
    let store = context.store
    let (text, before) = try stored {
      (try store.fetchedContent(of: item), try store.articleTranslation(of: item, into: language))
    }
    guard let text else { throw .failed("The article has no text to translate.") }
    let allPassages = ArticlePassages.of(text, title: found.title)
    let passages = allPassages.filter { ArticlePassages.needsTranslation($0, into: language) }
    var translated = before?.bySource ?? [:]
    var seen = Set(translated.keys)
    let missing = passages.filter { seen.insert($0).inserted }
    guard !missing.isEmpty else { return }

    let work = try await writer(choice.model, for: .translation)
    let basePrompt = work.prompt(.article, language: language)
    let batches = Batches.pieces(of: missing, first: Self.firstArticleBatch, size: Self.articleBatch)
    guard let firstBatch = batches.first else { return }
    let restBatches = Array(batches.dropFirst())
    let total = passages.count

    let persist: ([(String, String)]) async throws(StageStop) -> Void = { pairs in
      if Task.isCancelled { return }
      for (source, line) in pairs { translated[source] = line }
      try stored {
        let translation = try ArticleTranslation(
          language: language,
          passages: allPassages.compactMap { source in translated[source].map { .init(source: source, text: $0) } })
        try store.save(translation, of: item)
      }
      let done = passages.count { translated[$0] != nil }
      await queue.progress(
        item, stage: .translate, Fraction(Double(done) / Double(total)), step: .init(done: done, total: total))
      await context.notify([.translation(item)])
    }

    if !restBatches.isEmpty && work.settings.smart {
      async let extracted = work.extractGlossary(from: [found.title] + passages, kind: .article, language: language)
      let firstLines: [String]
      do throws(HostError) {
        firstLines = try await work.translate(firstBatch, using: basePrompt, foreground: true)
      } catch {
        throw .failed(Self.describe(error))
      }
      try await persist(Array(zip(firstBatch, firstLines)))
      guard !Task.isCancelled else { return }
      let sharedPrompt = basePrompt.with(glossary: await extracted)
      let indexedRest: [(batch: [String], previous: [String])] = restBatches.enumerated().map { offset, batch in
        let priorBatch = offset == 0 ? firstBatch : restBatches[offset - 1]
        return (batch, Array(priorBatch.suffix(2)))
      }
      let translate = {
        @Sendable (_: Int, entry: (batch: [String], previous: [String]))
          async throws(StageStop) -> [(String, String)] in
        let lines: [String]
        do throws(HostError) {
          lines = try await work.translate(entry.batch, using: sharedPrompt.with(previous: entry.previous))
        } catch {
          throw .failed(Self.describe(error))
        }
        return Array(zip(entry.batch, lines))
      }
      try await Batches.runUnordered(indexedRest, parallelism: work.parallelism, work: translate) {
        _, batch async throws(StageStop) in
        try await persist(batch)
      }
      return
    }

    let entries: [(batch: [String], previous: [String], foreground: Bool)] = batches.enumerated().map { index, batch in
      let prior = index == 0 ? [] : Array(batches[index - 1].suffix(2))
      return (batch, prior, index == 0)
    }
    let translate = {
      @Sendable (_: Int, entry: (batch: [String], previous: [String], foreground: Bool))
        async throws(StageStop) -> [(String, String)] in
      let lines: [String]
      do throws(HostError) {
        lines = try await work.translate(
          entry.batch, using: basePrompt.with(previous: entry.previous), foreground: entry.foreground)
      } catch {
        throw .failed(Self.describe(error))
      }
      return Array(zip(entry.batch, lines))
    }
    try await Batches.runUnordered(entries, parallelism: work.parallelism, work: translate) {
      _, batch async throws(StageStop) in
      try await persist(batch)
    }
  }
}
