import Darwin
import Foundation
import GRDB
import Synchronization

/// Single-file SQLite WAL translation cache with in-memory hot lookups, bulk `WHERE IN` reads, single-transaction
/// writes, O(1) trigger-maintained byte accounting, and byte-budget LRU eviction.
public final class TranslationCacheDatabase: Sendable {
  public static let defaultByteLimit: Int64 = 50 * 1024 * 1024
  public static let defaultTargetBytes: Int64 = 40 * 1024 * 1024
  private static let sqlChunkSize = 900
  private static let hotEntryLimit = 4096
  private static let hotByteCeiling: Int64 = 2 * 1024 * 1024
  private static let pendingTouchFlushThreshold = 2048

  private struct HotState: Sendable {
    var entries: [String: String] = [:]
    var hotBytes: Int64 = 0
    var pendingTouches: [String: Int64] = [:]
  }

  public let url: URL
  public let byteLimit: Int64
  public let targetBytes: Int64
  private let hotBudget: Int64
  private let pool: DatabasePool
  private let clock: Mutex<Int64>
  private let hot = Mutex(HotState())

  private init(url: URL, pool: DatabasePool, byteLimit: Int64, targetBytes: Int64) {
    self.url = url
    self.pool = pool
    self.byteLimit = byteLimit
    self.targetBytes = min(targetBytes, byteLimit)
    hotBudget = min(Self.hotByteCeiling, max(0, self.targetBytes))
    clock = Mutex(Int64(Date().timeIntervalSince1970 * 1_000_000))
  }

  /// Opens or creates the translation cache database in WAL mode. Recreates it if the cache file is unreadable.
  public static func open(
    at url: URL, byteLimit: Int64 = defaultByteLimit, targetBytes: Int64 = defaultTargetBytes
  ) throws -> TranslationCacheDatabase {
    do {
      return try openOnce(at: url, byteLimit: byteLimit, targetBytes: targetBytes)
    } catch {
      Self.removeDatabaseFiles(at: url)
      return try openOnce(at: url, byteLimit: byteLimit, targetBytes: targetBytes)
    }
  }

  private static func openOnce(
    at url: URL, byteLimit: Int64, targetBytes: Int64
  ) throws -> TranslationCacheDatabase {
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    let path = url.path(percentEncoded: false)
    if !FileManager.default.fileExists(atPath: path) {
      Self.removeCompanionFiles(at: url)
    }
    var configuration = Configuration()
    configuration.busyMode = .timeout(5)
    configuration.prepareDatabase { db in
      if !db.configuration.readonly {
        try db.execute(sql: "PRAGMA synchronous = NORMAL")
      }
      try db.execute(sql: "PRAGMA temp_store = MEMORY")
      try db.execute(sql: "PRAGMA cache_size = -16000")
      try db.execute(sql: "PRAGMA mmap_size = 67108864")
    }
    let pool = try DatabasePool(path: path, configuration: configuration)
    try pool.write { db in
      try db.execute(
        sql: """
          CREATE TABLE IF NOT EXISTS translation_cache (
            key TEXT PRIMARY KEY NOT NULL,
            value TEXT NOT NULL,
            bytes INTEGER NOT NULL,
            used_at INTEGER NOT NULL
          );
          CREATE INDEX IF NOT EXISTS translation_cache_used_at ON translation_cache(used_at);
          CREATE TABLE IF NOT EXISTS translation_cache_stats (
            id INTEGER PRIMARY KEY CHECK (id = 1),
            total_bytes INTEGER NOT NULL
          );
          INSERT OR IGNORE INTO translation_cache_stats (id, total_bytes)
            VALUES (1, COALESCE((SELECT SUM(bytes) FROM translation_cache), 0));
          CREATE TRIGGER IF NOT EXISTS translation_cache_ai AFTER INSERT ON translation_cache BEGIN
            UPDATE translation_cache_stats SET total_bytes = total_bytes + NEW.bytes WHERE id = 1;
          END;
          CREATE TRIGGER IF NOT EXISTS translation_cache_ad AFTER DELETE ON translation_cache BEGIN
            UPDATE translation_cache_stats SET total_bytes = MAX(0, total_bytes - OLD.bytes) WHERE id = 1;
          END;
          CREATE TRIGGER IF NOT EXISTS translation_cache_au AFTER UPDATE OF bytes ON translation_cache BEGIN
            UPDATE translation_cache_stats SET total_bytes = MAX(0, total_bytes - OLD.bytes + NEW.bytes) WHERE id = 1;
          END;
          """)
    }
    return TranslationCacheDatabase(url: url, pool: pool, byteLimit: byteLimit, targetBytes: targetBytes)
  }

  /// Reads all cached translations for `keys` using hot in-memory hits plus a single bulk `WHERE key IN (...)` read,
  /// coalescing `used_at` refreshes in memory so cache reads never take an exclusive SQLite write lock.
  public func read(keys: [TranslationCacheKey]) -> [TranslationCacheKey: String] {
    guard !keys.isEmpty else { return [:] }
    let usedAt = nextUsedAt()
    var uniqueMisses: [String] = []
    var seen: Set<String> = Set(minimumCapacity: keys.count)
    var found: [String: String] = Dictionary(minimumCapacity: keys.count)

    let shouldFlushTouches = hot.withLock { state in
      for key in keys where seen.insert(key.digest).inserted {
        if let hit = state.entries[key.digest] {
          found[key.digest] = hit
          state.pendingTouches[key.digest] = usedAt
        } else {
          uniqueMisses.append(key.digest)
        }
      }
      return state.pendingTouches.count >= Self.pendingTouchFlushThreshold
    }

    if !uniqueMisses.isEmpty {
      let loaded: [String: String] =
        (try? pool.read { db in
          var values: [String: String] = Dictionary(minimumCapacity: uniqueMisses.count)
          for start in stride(from: 0, to: uniqueMisses.count, by: Self.sqlChunkSize) {
            let slice = Array(uniqueMisses[start..<min(start + Self.sqlChunkSize, uniqueMisses.count)])
            let marks = Array(repeating: "?", count: slice.count).joined(separator: ",")
            let rows = try Row.fetchAll(
              db, sql: "SELECT key, value FROM translation_cache WHERE key IN (\(marks))",
              arguments: StatementArguments(slice))
            for row in rows {
              let digest: String = row["key"]
              let text: String = row["value"]
              values[digest] = text
            }
          }
          return values
        }) ?? [:]

      if !loaded.isEmpty {
        found.merge(loaded) { _, new in new }
        hot.withLock { state in
          for (digest, text) in loaded {
            state.pendingTouches[digest] = usedAt
            storeInHot(&state, digest: digest, text: text)
          }
        }
      }
    }

    if shouldFlushTouches {
      flushPendingTouches()
    }

    guard !found.isEmpty else { return [:] }
    var result: [TranslationCacheKey: String] = Dictionary(minimumCapacity: found.count)
    for (digest, text) in found {
      result[TranslationCacheKey(digest: digest)] = text
    }
    return result
  }

  /// Writes all entries in a single transaction, drains coalesced LRU touches, and evicts oldest rows if over budget.
  public func write(_ translations: [TranslationCacheKey: String]) throws {
    guard !translations.isEmpty else { return }
    let usedAt = nextUsedAt()
    let writtenDigests = Set(translations.keys.map(\.digest))
    let touches = hot.withLock { state -> [String: Int64] in
      let drained = state.pendingTouches
      state.pendingTouches.removeAll(keepingCapacity: true)
      return drained
    }
    var evictedDigests: [String] = []
    try pool.write { db in
      try applyTouches(touches, skipping: writtenDigests, in: db)
      let insert = try db.cachedStatement(
        sql: "INSERT OR REPLACE INTO translation_cache (key, value, bytes, used_at) VALUES (?, ?, ?, ?)")
      for (key, text) in translations {
        try insert.execute(arguments: [key.digest, text, Int64(text.utf8.count), usedAt])
      }
      let total =
        try Int64.fetchOne(db, sql: "SELECT total_bytes FROM translation_cache_stats WHERE id = 1")
        ?? (try Int64.fetchOne(db, sql: "SELECT COALESCE(SUM(bytes), 0) FROM translation_cache") ?? 0)
      if total > byteLimit {
        evictedDigests = try evict(in: db, currentTotal: total)
      }
    }
    hot.withLock { state in
      for doomed in evictedDigests {
        if let removed = state.entries.removeValue(forKey: doomed) {
          state.hotBytes = max(0, state.hotBytes - Int64(removed.utf8.count))
        }
        state.pendingTouches.removeValue(forKey: doomed)
      }
      let evictedSet = Set(evictedDigests)
      for (key, text) in translations where !evictedSet.contains(key.digest) {
        storeInHot(&state, digest: key.digest, text: text)
      }
    }
  }

  /// Total cached text bytes in O(1) from the trigger-maintained statistics row.
  public func bytes() -> Int64 {
    (try? pool.read { db in
      if let tracked = try Int64.fetchOne(db, sql: "SELECT total_bytes FROM translation_cache_stats WHERE id = 1") {
        return tracked
      }
      return try Int64.fetchOne(db, sql: "SELECT COALESCE(SUM(bytes), 0) FROM translation_cache") ?? 0
    }) ?? 0
  }

  /// Clears every cached entry, empties hot memory, compacts the database file, and truncates its WAL.
  public func clear() throws {
    hot.withLock { state in
      state.entries.removeAll()
      state.hotBytes = 0
      state.pendingTouches.removeAll()
    }
    try pool.write { db in
      try db.execute(sql: "DELETE FROM translation_cache")
      try db.execute(sql: "UPDATE translation_cache_stats SET total_bytes = 0 WHERE id = 1")
    }
    try pool.writeWithoutTransaction { db in
      try db.execute(sql: "VACUUM")
      try db.execute(sql: "PRAGMA wal_checkpoint(TRUNCATE)")
    }
  }

  private func flushPendingTouches() {
    let touches = hot.withLock { state -> [String: Int64] in
      let drained = state.pendingTouches
      state.pendingTouches.removeAll(keepingCapacity: true)
      return drained
    }
    guard !touches.isEmpty else { return }
    try? pool.write { db in
      try applyTouches(touches, skipping: [], in: db)
    }
  }

  private func applyTouches(_ touches: [String: Int64], skipping: Set<String>, in db: Database) throws {
    guard !touches.isEmpty else { return }
    let update = try db.cachedStatement(
      sql: "UPDATE translation_cache SET used_at = ? WHERE key = ? AND used_at < ?")
    for (digest, stamp) in touches where !skipping.contains(digest) {
      try update.execute(arguments: [stamp, digest, stamp])
    }
  }

  private func storeInHot(_ state: inout HotState, digest: String, text: String) {
    let cost = Int64(text.utf8.count)
    guard hotBudget > 0, cost <= hotBudget else { return }
    if let previous = state.entries[digest] {
      state.hotBytes = max(0, state.hotBytes - Int64(previous.utf8.count))
    }
    if state.entries.count >= Self.hotEntryLimit || state.hotBytes + cost > hotBudget {
      state.entries.removeAll(keepingCapacity: true)
      state.hotBytes = 0
    }
    state.entries[digest] = text
    state.hotBytes += cost
  }

  private func evict(in db: Database, currentTotal: Int64) throws -> [String] {
    var remaining = currentTotal
    var doomed: [String] = []
    let cursor = try Row.fetchCursor(
      db, sql: "SELECT key, bytes FROM translation_cache ORDER BY used_at ASC, key ASC")
    while remaining > targetBytes, let row = try cursor.next() {
      let digest: String = row["key"]
      let size: Int64 = row["bytes"]
      doomed.append(digest)
      remaining -= size
    }
    guard !doomed.isEmpty else { return [] }
    for start in stride(from: 0, to: doomed.count, by: Self.sqlChunkSize) {
      let slice = Array(doomed[start..<min(start + Self.sqlChunkSize, doomed.count)])
      let marks = Array(repeating: "?", count: slice.count).joined(separator: ",")
      try db.execute(
        sql: "DELETE FROM translation_cache WHERE key IN (\(marks))",
        arguments: StatementArguments(slice))
    }
    return doomed
  }

  private func nextUsedAt() -> Int64 {
    let now = Int64(Date().timeIntervalSince1970 * 1_000_000)
    return clock.withLock { last in
      let next = max(last + 1, now)
      last = next
      return next
    }
  }

  private static func removeDatabaseFiles(at url: URL) {
    try? FileManager.default.removeItem(at: url)
    removeCompanionFiles(at: url)
  }

  private static func removeCompanionFiles(at url: URL) {
    let path = url.path(percentEncoded: false)
    for suffix in ["-wal", "-shm"] {
      try? FileManager.default.removeItem(at: URL(filePath: path + suffix))
    }
  }
}

/// Bounded stat-validated pool cache so repeated `Store` translation-cache calls reuse an open SQLite handle.
final class TranslationCachePoolStore: Sendable {
  static let shared = TranslationCachePoolStore()

  private struct Identity: Equatable, Sendable {
    let device: Int32
    let inode: UInt64

    static func of(_ path: String) -> Identity? {
      var info = Darwin.stat()
      guard fstatat(AT_FDCWD, path, &info, 0) == 0 else { return nil }
      return Identity(device: info.st_dev, inode: info.st_ino)
    }
  }

  private struct Entry: Sendable {
    let path: String
    let identity: Identity
    let database: TranslationCacheDatabase
  }

  private static let capacity = 4
  private let entries = Mutex<[Entry]>([])

  func existing(at url: URL) -> TranslationCacheDatabase? {
    let path = url.path(percentEncoded: false)
    guard let current = Identity.of(path) else {
      forget(at: url)
      return nil
    }
    return entries.withLock { list in
      if let index = list.firstIndex(where: { $0.path == path }) {
        if list[index].identity == current {
          return list[index].database
        }
        list.remove(at: index)
      }
      return nil
    }
  }

  func open(at url: URL) throws -> TranslationCacheDatabase {
    if let hit = existing(at: url) { return hit }
    let database = try TranslationCacheDatabase.open(at: url)
    let path = url.path(percentEncoded: false)
    if let identity = Identity.of(path) {
      entries.withLock { list in
        list.removeAll { $0.path == path }
        list.append(Entry(path: path, identity: identity, database: database))
        if list.count > Self.capacity {
          list.removeFirst(list.count - Self.capacity)
        }
      }
    }
    return database
  }

  func forget(at url: URL) {
    let path = url.path(percentEncoded: false)
    entries.withLock { list in
      list.removeAll { $0.path == path }
    }
  }
}
