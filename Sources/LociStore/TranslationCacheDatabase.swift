import Darwin
import Foundation
import GRDB
import Synchronization

/// Single-file SQLite WAL translation cache with batched reads/writes and byte-budget LRU eviction.
public final class TranslationCacheDatabase: Sendable {
  public static let defaultByteLimit: Int64 = 50 * 1024 * 1024
  public static let defaultTargetBytes: Int64 = 40 * 1024 * 1024

  public let url: URL
  public let byteLimit: Int64
  public let targetBytes: Int64
  private let pool: DatabasePool
  private let clock: Mutex<Int64>

  private init(url: URL, pool: DatabasePool, byteLimit: Int64, targetBytes: Int64) {
    self.url = url
    self.pool = pool
    self.byteLimit = byteLimit
    self.targetBytes = min(targetBytes, byteLimit)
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
      try db.execute(sql: "PRAGMA cache_size = -8000")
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
          """)
    }
    return TranslationCacheDatabase(url: url, pool: pool, byteLimit: byteLimit, targetBytes: targetBytes)
  }

  /// Reads all cached translations for `keys` in one batched SQLite transaction and refreshes `used_at` on hits.
  public func read(keys: [TranslationCacheKey]) -> [TranslationCacheKey: String] {
    var unique: [String] = []
    var seen: Set<String> = []
    unique.reserveCapacity(keys.count)
    for key in keys where seen.insert(key.digest).inserted {
      unique.append(key.digest)
    }
    guard !unique.isEmpty else { return [:] }
    let found: [String: String]
    do {
      found = try pool.read { db in
        var values: [String: String] = Dictionary(minimumCapacity: unique.count)
        for start in stride(from: 0, to: unique.count, by: 500) {
          let slice = Array(unique[start..<min(start + 500, unique.count)])
          let marks = slice.map { _ in "?" }.joined(separator: ",")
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
      }
    } catch {
      return [:]
    }
    guard !found.isEmpty else { return [:] }
    let hitDigests = Array(found.keys)
    let usedAt = nextUsedAt()
    try? pool.write { db in
      for start in stride(from: 0, to: hitDigests.count, by: 500) {
        let slice = Array(hitDigests[start..<min(start + 500, hitDigests.count)])
        let marks = slice.map { _ in "?" }.joined(separator: ",")
        var arguments: [any DatabaseValueConvertible] = [usedAt]
        arguments.append(contentsOf: slice)
        try db.execute(
          sql: "UPDATE translation_cache SET used_at = ? WHERE key IN (\(marks))",
          arguments: StatementArguments(arguments))
      }
    }
    var result: [TranslationCacheKey: String] = Dictionary(minimumCapacity: found.count)
    for (digest, text) in found {
      result[TranslationCacheKey(digest: digest)] = text
    }
    return result
  }

  /// Writes all entries in a single transaction and evicts the least-recently-used rows when over `byteLimit`.
  public func write(_ translations: [TranslationCacheKey: String]) throws {
    guard !translations.isEmpty else { return }
    let usedAt = nextUsedAt()
    try pool.write { db in
      let insert = try db.cachedStatement(
        sql: "INSERT OR REPLACE INTO translation_cache (key, value, bytes, used_at) VALUES (?, ?, ?, ?)")
      for (key, text) in translations {
        try insert.execute(arguments: [key.digest, text, Int64(text.utf8.count), usedAt])
      }
      let total = try Int64.fetchOne(db, sql: "SELECT COALESCE(SUM(bytes), 0) FROM translation_cache") ?? 0
      if total > byteLimit {
        try evict(in: db, currentTotal: total)
      }
    }
  }

  /// Total cached text bytes in O(1) SQLite query.
  public func bytes() -> Int64 {
    (try? pool.read { db in
      try Int64.fetchOne(db, sql: "SELECT COALESCE(SUM(bytes), 0) FROM translation_cache") ?? 0
    }) ?? 0
  }

  /// Clears every cached entry, compacts the database file, and truncates its WAL.
  public func clear() throws {
    try pool.write { db in
      try db.execute(sql: "DELETE FROM translation_cache")
    }
    try pool.writeWithoutTransaction { db in
      try db.execute(sql: "VACUUM")
      try db.execute(sql: "PRAGMA wal_checkpoint(TRUNCATE)")
    }
  }

  private func evict(in db: Database, currentTotal: Int64) throws {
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
    guard !doomed.isEmpty else { return }
    for start in stride(from: 0, to: doomed.count, by: 500) {
      let slice = Array(doomed[start..<min(start + 500, doomed.count)])
      let marks = slice.map { _ in "?" }.joined(separator: ",")
      try db.execute(
        sql: "DELETE FROM translation_cache WHERE key IN (\(marks))",
        arguments: StatementArguments(slice))
    }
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
