import Foundation
import LociMedia
import LociModel
import LociStore

/// The stages a model service does: translating the transcript and finding chapters.
extension JobRun {
  /// How many sentences go to the agent at once; sentences stream out live within each batch while the first
  /// micro-batch of 8 fires immediately at `t=0` for sub-second first-screen display.
  static let translationBatch = 60
  static let firstTranslationBatch = 8
  private static let glossaryPatience = Duration.milliseconds(1200)

  /// Translates into the language chosen when the item was taken in, or the reader's, with the model chosen
  /// for it; unless the transcript is in that language already or a translation fits. Streamed sentences are
  /// coalesced into the work folder and reported with exact step counts, so a paused or quit translation carries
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

  fileprivate struct PartialTranslation: Codable {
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
    let initial = translatedMapSoFar(partial, of: sentences.count, identity: identity)
    let total = sentences.count
    await queue.progress(
      item, stage: .translate, Fraction(Double(initial.count) / Double(total)),
      step: .init(done: initial.count, total: total))

    let state = TranscriptTranslationState(byIndex: initial)
    let sourceDigest = Self.source(of: sentences)
    let flusher = makeTranscriptFlusher(
      state: state, total: total, partial: partial, identity: identity, sourceDigest: sourceDigest)

    let uncached = (0..<total).filter { initial[$0] == nil }
    let neededSet = Set(
      ArticlePassages.filterTranslatable(uncached.map { sentences[$0] }, into: basePrompt.language))
    var instantPairs: [(Int, String)] = []
    var missingIndices: [Int] = []
    for idx in uncached {
      let text = sentences[idx]
      let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
      if !trimmed.isEmpty, !neededSet.contains(text) {
        instantPairs.append((idx, text))
      } else {
        missingIndices.append(idx)
      }
    }

    if !missingIndices.isEmpty, !work.settings.smart {
      let cachedHits = await work.cached(missingIndices.map { sentences[$0] }, using: basePrompt)
      if !cachedHits.isEmpty {
        var stillMissing: [Int] = []
        for idx in missingIndices {
          if let hit = cachedHits[sentences[idx]] {
            instantPairs.append((idx, hit))
          } else {
            stillMissing.append(idx)
          }
        }
        missingIndices = stillMissing
      }
    } else if !missingIndices.isEmpty {
      let firstSlice = Array(missingIndices.prefix(Self.firstTranslationBatch))
      let cachedFirst = await work.cached(firstSlice.map { sentences[$0] }, using: basePrompt)
      if !cachedFirst.isEmpty {
        var resolvedFirst: Set<Int> = []
        for idx in firstSlice {
          if let hit = cachedFirst[sentences[idx]] {
            instantPairs.append((idx, hit))
            resolvedFirst.insert(idx)
          }
        }
        if !resolvedFirst.isEmpty {
          missingIndices.removeAll { resolvedFirst.contains($0) }
        }
      }
    }

    if !instantPairs.isEmpty {
      await flusher.emit(instantPairs)
      try await flusher.drain()
    }
    guard !missingIndices.isEmpty else {
      let done = await state.snapshot()
      return (0..<total).compactMap { done[$0] }
    }

    let indexBatches = Batches.pieces(
      of: missingIndices, first: Self.firstTranslationBatch, size: Self.translationBatch)
    guard let firstIndices = indexBatches.first else {
      let done = await state.snapshot()
      return (0..<total).compactMap { done[$0] }
    }
    let restIndices = Array(indexBatches.dropFirst())

    if !restIndices.isEmpty && work.settings.smart {
      let firstBatch = firstIndices.map { sentences[$0] }
      let firstPrompt = basePrompt.with(previous: Self.windowBefore(firstIndices.first ?? 0, in: sentences))
      let glossaryLanguage = basePrompt.language
      let glossaryTask = Task { () -> String? in
        await work.extractGlossary(from: sentences, kind: .transcript, language: glossaryLanguage)
      }
      defer { glossaryTask.cancel() }

      let firstLines: [String]
      do throws(HostError) {
        firstLines = try await work.translate(firstBatch, using: firstPrompt, foreground: true) { offset, text in
          guard firstIndices.indices.contains(offset) else { return }
          await flusher.emit(firstIndices[offset], text)
        }
      } catch {
        try? await flusher.drain()
        throw .failed(Self.describe(error))
      }
      await flusher.emit(Array(zip(firstIndices, firstLines)))
      try await flusher.drain()
      if Task.isCancelled {
        let done = await state.snapshot()
        return (0..<total).compactMap { done[$0] }
      }

      let extracted = await glossaryTask.value(within: Self.glossaryPatience) ?? nil
      let sharedPrompt = basePrompt.with(glossary: extracted)
      let flatRest = restIndices.flatMap { $0 }
      let cachedRest = await work.cached(flatRest.map { sentences[$0] }, using: sharedPrompt)
      var remainingRestIndices = flatRest
      if !cachedRest.isEmpty {
        var restHits: [(Int, String)] = []
        remainingRestIndices = []
        for idx in flatRest {
          if let hit = cachedRest[sentences[idx]] {
            restHits.append((idx, hit))
          } else {
            remainingRestIndices.append(idx)
          }
        }
        await flusher.emit(restHits)
        try await flusher.drain()
      }
      if !remainingRestIndices.isEmpty {
        let remainingBatches = Batches.pieces(of: remainingRestIndices, size: Self.translationBatch)
        try await translate(remainingBatches, of: sentences, using: sharedPrompt, work: work, flusher: flusher)
      }
      let done = await state.snapshot()
      return (0..<total).compactMap { done[$0] }
    }

    try await translate(
      indexBatches, of: sentences, using: basePrompt, work: work, firstIsForeground: true, flusher: flusher)
    let done = await state.snapshot()
    return (0..<total).compactMap { done[$0] }
  }

  private func translate(
    _ batches: [[Int]], of sentences: [String], using prompt: TranslationPrompt, work: TranscriptWork,
    firstIsForeground: Bool = false, flusher: ProgressiveFlusher<Int>
  ) async throws(StageStop) {
    let entries: [(indices: [Int], batch: [String], previous: [String], foreground: Bool)] =
      batches.enumerated().map { offset, batch in
        (
          batch,
          batch.map { sentences[$0] },
          Self.windowBefore(batch.first ?? 0, in: sentences),
          firstIsForeground && offset == 0
        )
      }
    var patience = Patience()
    do throws(StageStop) {
      try await Batches.runUnordered(entries, parallelism: work.parallelism) {
        @Sendable
        (
          _: Int,
          entry: (indices: [Int], batch: [String], previous: [String], foreground: Bool)
        ) async throws(StageStop) -> PartialAnswer in
        let indices = entry.indices
        return await work.translateInParts(
          entry.batch, using: prompt.with(previous: entry.previous), foreground: entry.foreground
        ) { offset, text in
          guard indices.indices.contains(offset) else { return }
          await flusher.emit(indices[offset], text)
        }
      } keep: { index, answer async throws(StageStop) in
        let pairs = answer.lines.compactMap { offset, value -> (Int, String)? in
          guard batches[index].indices.contains(offset) else { return nil }
          return (batches[index][offset], value)
        }
        await flusher.emit(pairs)
        try patience.note(answer)
      }
    } catch {
      try? await flusher.drain()
      throw error
    }
    try await flusher.drain()
    if let reason = patience.reason, !Task.isCancelled { throw .failed(reason) }
  }

  private func makeTranscriptFlusher(
    state: TranscriptTranslationState, total: Int, partial: String, identity: String, sourceDigest: String
  ) -> ProgressiveFlusher<Int> {
    let targetItem = item
    let context = context
    let queue = queue
    return ProgressiveFlusher<Int> { pairs async throws(StageStop) in
      if Task.isCancelled || pairs.isEmpty { return }
      let (byIndex, contiguous) = await state.merge(pairs)
      do {
        let kept = try JSONEncoder().encode(
          PartialTranslation(identity: identity, source: sourceDigest, lines: contiguous, byIndex: byIndex))
        _ = try context.store.saveWork(kept, named: partial, of: targetItem)
      } catch {
        throw .failed(Self.describe(HostError(error)))
      }
      let done = byIndex.count
      await queue.progress(
        targetItem, stage: .translate, Fraction(Double(done) / Double(total)),
        step: .init(done: done, total: total))
      await context.notify([.translation(targetItem)])
    }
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

private actor TranscriptTranslationState {
  private var byIndex: [Int: String]

  init(byIndex: [Int: String]) {
    self.byIndex = byIndex
  }

  func merge(_ pairs: [(Int, String)]) -> (byIndex: [Int: String], contiguous: [String]) {
    for (index, line) in pairs {
      byIndex[index] = line
    }
    var contiguous: [String] = []
    while let line = byIndex[contiguous.count] {
      contiguous.append(line)
    }
    return (byIndex, contiguous)
  }

  func snapshot() -> [Int: String] {
    byIndex
  }
}
