import Foundation
import LociModel
import LociStore

actor TranslationCache {
  private typealias Answers = [TranslationCacheKey: String]

  private enum Outcome: Sendable {
    case translated(Answers)
    case failed(HostError)
    case cancelled
  }

  private actor Flight {
    private var outcome: Outcome?
    private var waiters: [CheckedContinuation<Outcome, Never>] = []

    func result() async -> Outcome {
      if let outcome { return outcome }
      return await withCheckedContinuation { waiters.append($0) }
    }

    func finish(_ outcome: Outcome) {
      self.outcome = outcome
      for waiter in waiters { waiter.resume(returning: outcome) }
      waiters.removeAll()
    }
  }

  private let store: Store
  private let byteLimit: Int64
  private let targetBytes: Int64
  private var database: TranslationCacheDatabase?
  private var pending: [TranslationCacheKey: Flight] = [:]
  private var generation = 0
  private var writeGeneration = 0

  init(
    store: Store,
    byteLimit: Int64 = TranslationCacheDatabase.defaultByteLimit,
    targetBytes: Int64 = TranslationCacheDatabase.defaultTargetBytes
  ) {
    self.store = store
    self.byteLimit = byteLimit
    self.targetBytes = targetBytes
  }

  func bytes() -> Int64 {
    if let database { return database.bytes() }
    return store.translationCacheBytes()
  }

  func clear() throws(HostError) {
    let existing = database
    try attempt {
      if let existing {
        try existing.clear()
        store.removeLegacyTranslationCacheFolder()
      } else {
        try store.clearTranslationCache()
      }
    }
    generation += 1
    writeGeneration += 1
    pending.removeAll()
  }

  func translate(
    _ source: [String], keyedBy identity: [String],
    ask: @Sendable ([String]) async throws(HostError) -> [String]
  ) async throws(HostError) -> [String] {
    let normalized = Self.normalizedIdentity(identity)
    let keys = source.map { TranslationCacheKey(normalized + [$0]) }
    let pairs = Array(zip(keys, source))
    let count = Set(keys).count
    var answers: Answers = [:]
    while answers.count < count {
      guard !Task.isCancelled else { throw .invalidRequest("Translation was cancelled.") }
      var missingKeys: [TranslationCacheKey] = []
      var seenMissing: Set<TranslationCacheKey> = []
      for (key, _) in pairs where answers[key] == nil && pending[key] == nil && seenMissing.insert(key).inserted {
        missingKeys.append(key)
      }
      if !missingKeys.isEmpty, let db = try? openDatabase() {
        let beforeRead = writeGeneration
        let hits = await Self.readBatch(missingKeys, from: db)
        answers.merge(hits) { _, new in new }
        if writeGeneration != beforeRead {
          let stillMissing = missingKeys.filter { answers[$0] == nil && pending[$0] == nil }
          if !stillMissing.isEmpty {
            let extra = await Self.readBatch(stillMissing, from: db)
            answers.merge(extra) { _, new in new }
          }
        }
      }
      let flight = Flight()
      var needed: [(TranslationCacheKey, String)] = []
      var waiting: [TranslationCacheKey: Flight] = [:]
      var seen: Set<TranslationCacheKey> = []
      for (key, text) in pairs where answers[key] == nil && seen.insert(key).inserted {
        if let existing = pending[key] {
          waiting[key] = existing
        } else {
          needed.append((key, text))
          pending[key] = flight
        }
      }
      if !needed.isEmpty {
        let generation = generation
        let db = try? openDatabase()
        let outcome = await fetch(needed, generation: generation, database: db, ask: ask)
        if generation == self.generation {
          for (key, _) in needed { pending[key] = nil }
        }
        await flight.finish(outcome)
        switch outcome {
        case .translated(let found): answers.merge(found) { _, new in new }
        case .failed(let error): throw error
        case .cancelled: throw .invalidRequest("Translation was cancelled.")
        }
      }
      for (key, existing) in waiting {
        switch await existing.result() {
        case .translated(let found): answers[key] = found[key]
        case .failed(let error): throw error
        case .cancelled: continue
        }
      }
    }
    return keys.compactMap { answers[$0] }
  }

  /// Normalizes identity components so trailing slashes or casing differences on endpoint URLs do not bust the cache.
  static func normalizedIdentity(_ identity: [String]) -> [String] {
    identity.map(Self.normalizeComponent)
  }

  private static func normalizeComponent(_ value: String) -> String {
    let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
    let lower = trimmed.lowercased()
    guard lower.hasPrefix("http://") || lower.hasPrefix("https://"),
      var components = URLComponents(string: trimmed)
    else { return value }
    components.scheme = components.scheme?.lowercased()
    components.host = components.host?.lowercased()
    while components.path.count > 1, components.path.hasSuffix("/") {
      components.path.removeLast()
    }
    if components.path == "/" {
      components.path = ""
    }
    return components.string ?? trimmed
  }

  private func openDatabase() throws -> TranslationCacheDatabase {
    if let database { return database }
    let opened = try store.openTranslationCache(byteLimit: byteLimit, targetBytes: targetBytes)
    database = opened
    return opened
  }

  private func fetch(
    _ needed: [(TranslationCacheKey, String)], generation: Int, database: TranslationCacheDatabase?,
    ask: @Sendable ([String]) async throws(HostError) -> [String]
  ) async -> Outcome {
    do throws(HostError) {
      let lines = try await ask(needed.map { $0.1 })
      guard !Task.isCancelled else { return .cancelled }
      guard lines.count == needed.count else {
        throw .invalidRequest("The translation has \(lines.count) lines for \(needed.count) inputs.")
      }
      let answers = Dictionary(uniqueKeysWithValues: zip(needed.map { $0.0 }, lines))
      if generation == self.generation {
        if let database {
          try await Self.writeBatch(answers, to: database)
        } else {
          try attempt { try store.cacheTranslations(answers) }
        }
        writeGeneration += 1
      }
      return .translated(answers)
    } catch {
      return Task.isCancelled ? .cancelled : .failed(error)
    }
  }

  @concurrent nonisolated private static func readBatch(
    _ keys: [TranslationCacheKey], from database: TranslationCacheDatabase
  ) async -> Answers {
    database.read(keys: keys)
  }

  @concurrent nonisolated private static func writeBatch(
    _ answers: Answers, to database: TranslationCacheDatabase
  ) async throws(HostError) {
    try attempt { try database.write(answers) }
  }
}
