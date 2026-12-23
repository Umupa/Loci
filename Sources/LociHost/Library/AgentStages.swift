import Foundation
import LociMedia
import LociModel
import LociStore

/// The stages a model service does: translating the transcript and finding chapters.
extension JobRun {
  /// How many sentences go to the agent at once; each batch is kept as it comes back. The first batch is
  /// smaller so the first sentences show soon.
  static let translationBatch = 60
  static let firstTranslationBatch = 8

  /// Translates into the language chosen when the item was taken in, or the reader's, with the model chosen
  /// for it; unless the transcript is in that language already or a translation fits. Batches are kept in the
  /// work folder as they come back and reported with exact step counts, so a paused or quit translation carries
  /// on seamlessly from the untranslated sentences.
  func translate(_ item: Item) async throws(StageStop) {
    guard let transcript = try stored({ try context.store.transcript(of: item.id) }), !transcript.segments.isEmpty
    else { return }
    let chosen = context.choice(of: item.id)?.translation
    let target = chosen?.language ?? context.targetLanguage
    if let spoken = transcript.language, Self.primary(spoken) == Self.primary(target) { return }
    let translations = try stored { try context.store.translations(of: item.id) }
    if translations.contains(where: { $0.language == target && $0.fits(transcript) }) { return }
    let work = try await writer(chosen?.model, for: .translation)
    let sentences = transcript.segments.map(\.text)
    let basePrompt = work.prompt(.transcript, language: target)
    let identity = TranslationCacheKey(work.identity + basePrompt.cacheIdentity + [Self.source(of: sentences)]).digest
    let partial = Self.partial(target)
    let lines = try await translate(sentences, using: basePrompt, work: work, partial: partial, identity: identity)
    if Task.isCancelled { return }
    let translation = try stored { try Translation(language: target, lines: lines) }
    guard translation.fits(transcript) else {
      throw .failed("the translation has \(translation.lines.count) lines for \(transcript.segments.count) sentences")
    }
    try stored { try context.store.save(translation, of: item.id) }
    try? context.store.removeWork(named: partial, of: item.id)
  }

  /// Where the batches translated so far are kept.
  static func partial(_ language: String) -> String {
    "translating-\(language).json"
  }

  private struct PartialTranslation: Codable {
    let identity: String
    /// Which sentences these are the translation of, so they are shown only against them.
    let source: String?
    var lines: [String]
    var byIndex: [Int: String]?
  }

  /// The sentences of `transcript` translated into `language` so far, while its translation is being made.
  static func translating(_ transcript: Transcript, into language: String, of item: EntityID, in store: Store)
    -> Translation?
  {
    guard let text = try? store.workText(named: partial(language), of: item),
      let saved = try? JSONDecoder().decode(PartialTranslation.self, from: Data(text.utf8)),
      saved.source == source(of: transcript.segments.map(\.text)), saved.lines.count <= transcript.segments.count,
      !saved.lines.isEmpty
    else { return nil }
    return try? Translation(language: language, lines: saved.lines)
  }

  private static func source(of sentences: [String]) -> String {
    TranslationCacheKey(sentences).digest
  }

  private func translate(
    _ sentences: [String], using basePrompt: TranslationPrompt, work: TranscriptWork, partial: String, identity: String
  ) async throws(StageStop) -> [String] {
    var byIndex = translatedMapSoFar(partial, of: sentences.count, identity: identity)
    let total = sentences.count
    await queue.progress(
      item, stage: .translate, Fraction(Double(byIndex.count) / Double(total)),
      step: .init(done: byIndex.count, total: total))
    let missingIndices = (0..<total).filter { byIndex[$0] == nil }
    guard !missingIndices.isEmpty else { return (0..<total).compactMap { byIndex[$0] } }

    let sourceDigest = Self.source(of: sentences)
    let persist: ([(Int, String)]) async throws(StageStop) -> Void = { pairs in
      if Task.isCancelled { return }
      for (idx, line) in pairs { byIndex[idx] = line }
      var contiguous: [String] = []
      while let line = byIndex[contiguous.count] { contiguous.append(line) }
      try stored {
        let kept = try JSONEncoder().encode(
          PartialTranslation(identity: identity, source: sourceDigest, lines: contiguous, byIndex: byIndex))
        _ = try context.store.saveWork(kept, named: partial, of: item)
      }
      let done = byIndex.count
      await queue.progress(
        item, stage: .translate, Fraction(Double(done) / Double(total)), step: .init(done: done, total: total))
      await context.notify([.translation(item)])
    }

    let indexBatches = Batches.pieces(
      of: missingIndices, first: Self.firstTranslationBatch, size: Self.translationBatch)
    guard let firstIndices = indexBatches.first else { return (0..<total).compactMap { byIndex[$0] } }
    let restIndices = Array(indexBatches.dropFirst())

    if !restIndices.isEmpty && work.settings.smart {
      let firstBatch = firstIndices.map { sentences[$0] }
      let firstPrompt = basePrompt.with(previous: Self.windowBefore(firstIndices.first ?? 0, in: sentences))
      async let extracted = work.extractGlossary(from: sentences, kind: .transcript, language: basePrompt.language)
      let firstLines: [String]
      do throws(HostError) {
        firstLines = try await work.translate(firstBatch, using: firstPrompt, foreground: true)
      } catch {
        throw .failed(Self.describe(error))
      }
      try await persist(Array(zip(firstIndices, firstLines)))
      guard !Task.isCancelled else { return (0..<total).compactMap { byIndex[$0] } }
      let sharedPrompt = basePrompt.with(glossary: await extracted)
      let workBatches: [(indices: [Int], batch: [String], previous: [String])] = restIndices.map { indices in
        (indices, indices.map { sentences[$0] }, Self.windowBefore(indices.first ?? 0, in: sentences))
      }
      let translate = {
        @Sendable (_: Int, entry: (indices: [Int], batch: [String], previous: [String]))
          async throws(StageStop) -> [(Int, String)] in
        let translated: [String]
        do throws(HostError) {
          translated = try await work.translate(entry.batch, using: sharedPrompt.with(previous: entry.previous))
        } catch {
          throw .failed(Self.describe(error))
        }
        return Array(zip(entry.indices, translated))
      }
      try await Batches.runUnordered(workBatches, parallelism: work.parallelism, work: translate) {
        _, pairs async throws(StageStop) in
        try await persist(pairs)
      }
      return (0..<total).compactMap { byIndex[$0] }
    }

    let workBatches: [(indices: [Int], batch: [String], previous: [String], foreground: Bool)] =
      indexBatches.enumerated()
      .map { offset, indices in
        (indices, indices.map { sentences[$0] }, Self.windowBefore(indices.first ?? 0, in: sentences), offset == 0)
      }
    let translate = {
      @Sendable
      (
        _: Int, entry: (indices: [Int], batch: [String], previous: [String], foreground: Bool)
      ) async throws(StageStop) -> [(Int, String)] in
      let translated: [String]
      do throws(HostError) {
        translated = try await work.translate(
          entry.batch, using: basePrompt.with(previous: entry.previous), foreground: entry.foreground)
      } catch {
        throw .failed(Self.describe(error))
      }
      return Array(zip(entry.indices, translated))
    }
    try await Batches.runUnordered(workBatches, parallelism: work.parallelism, work: translate) {
      _, pairs async throws(StageStop) in
      try await persist(pairs)
    }
    return (0..<total).compactMap { byIndex[$0] }
  }

  private static func windowBefore(_ index: Int, in sentences: [String]) -> [String] {
    guard index > 0 else { return [] }
    let start = max(0, index - 2)
    return Array(sentences[start..<index])
  }

  private func translatedMapSoFar(_ name: String, of count: Int, identity: String) -> [Int: String] {
    guard let text = try? context.store.workText(named: name, of: item),
      let saved = try? JSONDecoder().decode(PartialTranslation.self, from: Data(text.utf8)),
      saved.identity == identity
    else { return [:] }
    if let map = saved.byIndex {
      return map.filter { (0..<count).contains($0.key) }
    }
    guard saved.lines.count <= count else { return [:] }
    return Dictionary(uniqueKeysWithValues: saved.lines.enumerated().map { ($0.offset, $0.element) })
  }

  /// Asks for chapters, unless the site gave them.
  func outline(_ item: Item) async throws(StageStop) {
    guard let transcript = try stored({ try context.store.transcript(of: item.id) }), !transcript.segments.isEmpty,
      try stored({ try context.store.outline(of: item.id) })?.chapters.isEmpty ?? true
    else { return }
    let work = try await writer(nil, for: .chapters)
    let outline: Outline
    do throws(HostError) {
      outline = try await work.agent.outline(transcript, title: item.title)
    } catch {
      throw .failed(Self.describe(error))
    }
    if Task.isCancelled { return }
    try stored { try context.store.save(outline, of: item.id) }
  }

  /// The model service `request` is done with, preferring `choice`; waits until one is configured.
  func writer(_ choice: ModelChoice?, for request: ModelWork.Request) async throws(StageStop) -> TranscriptWork {
    let work: TranscriptWork?
    do throws(HostError) {
      work = try await context.modelWork(preferring: choice, for: request)
    } catch {
      throw .failed(Self.describe(error))
    }
    guard let work else { throw .wait(.modelService) }
    return work
  }

  static func primary(_ tag: String) -> String {
    String(tag.split(separator: "-").first ?? "").lowercased()
  }

  static func describe(_ error: HostError) -> String {
    switch error {
    case .notFound(let what): "not found: \(what)"
    case .invalidRequest(let reason), .storage(let reason): reason
    case .alreadyExists(let id): "already exists: \(id)"
    case .invalidFile(let problem): problem.reason
    case .offline: "the Mac is offline"
    case .olderMac: "the other Mac runs an older Loci"
    case .unsupportedBook(let problem): "not a book Loci can read: \(problem.rawValue)"
    }
  }
}
