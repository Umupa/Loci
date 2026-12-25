import Foundation
import GRDB
import LociModel

/// `loci.sqlite`: mirrors of the files for querying and search, plus state that lives only here.
///
/// The mirrors can always be rebuilt from the files, and the files win whenever the two disagree.
public struct StoreDatabase: Sendable {
  let queue: any DatabaseWriter
  let queryCache = QueryCache()

  private init(_ queue: any DatabaseWriter, preflighted: Bool) throws(DatabaseOpenError) {
    self.queue = queue
    do {
      if preflighted {
        try Schema.migrate(queue)
      } else {
        try Schema.prepare(queue)
      }
      try Schema.ensureMirrorStampTable(queue)
    } catch let error as DatabaseOpenError {
      throw error
    } catch {
      throw .unreadable(String(describing: error))
    }
  }

  /// Opens the database at `url`, creating it if needed. A database that cannot be used is left as it is.
  public static func open(at url: URL) throws(DatabaseOpenError) -> StoreDatabase {
    let path = url.path(percentEncoded: false)
    if FileManager.default.fileExists(atPath: path) {
      var check = Configuration()
      check.readonly = canReadAlone(path)
      check.busyMode = .timeout(5)
      do {
        let reader = try DatabaseQueue(path: path, configuration: check)
        try Schema.preflight(reader)
      } catch let error as DatabaseOpenError {
        throw error
      } catch {
        throw .unreadable(String(describing: error))
      }
    } else {
      for suffix in ["-wal", "-shm"] {
        let companion = URL(filePath: path + suffix)
        if FileManager.default.fileExists(atPath: companion.path(percentEncoded: false)) {
          try? FileManager.default.removeItem(at: companion)
        }
      }
    }
    let pool: DatabasePool
    do {
      try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
      var configuration = Configuration()
      configuration.busyMode = .timeout(5)
      configuration.maximumReaderCount = 8
      configuration.prepareDatabase { db in
        if !db.configuration.readonly {
          try db.execute(sql: "PRAGMA synchronous = NORMAL")
          try db.execute(sql: "PRAGMA journal_size_limit = 67108864")
        }
        try db.execute(sql: "PRAGMA temp_store = MEMORY")
        try db.execute(sql: "PRAGMA cache_size = -32000")
        try db.execute(sql: "PRAGMA mmap_size = 268435456")
      }
      pool = try DatabasePool(path: path, configuration: configuration)
    } catch {
      throw .unreadable(String(describing: error))
    }
    return try StoreDatabase(pool, preflighted: true)
  }

  /// Whether a connection that may not write can open the database at `path`. SQLite reads one in WAL mode only
  /// through its `-shm` file and makes that file when it is missing, as after the database alone came back from a
  /// backup; a connection that may not write cannot make it.
  private static func canReadAlone(_ path: String) -> Bool {
    FileManager.default.fileExists(atPath: path + "-shm")
  }

  /// A database that lives only in memory, for tests and previews.
  public static func inMemory() throws(DatabaseOpenError) -> StoreDatabase {
    do {
      return try StoreDatabase(DatabaseQueue(), preflighted: false)
    } catch let error as DatabaseOpenError {
      throw error
    } catch {
      throw .unreadable(String(describing: error))
    }
  }

  /// Moves an unusable database aside as `<name>.unusable-<milliseconds>` and opens a new, empty one.
  ///
  /// The mirrors come back with the next rebuild; reading positions do not, so the caller must tell the
  /// person. The moved file is returned so it can be recovered by hand.
  public static func replace(at url: URL, now: Timestamp) throws -> (database: StoreDatabase, setAside: URL) {
    let setAside = url.deletingLastPathComponent()
      .appending(path: "\(url.lastPathComponent).unusable-\(now.millisecondsSince1970)")
    try FileManager.default.moveItem(at: url, to: setAside)
    for suffix in ["-wal", "-shm"] {
      let companion = URL(filePath: url.path(percentEncoded: false) + suffix)
      if FileManager.default.fileExists(atPath: companion.path(percentEncoded: false)) {
        try FileManager.default.removeItem(at: companion)
      }
    }
    return (try open(at: url), setAside)
  }
}

/// Why a database could not be opened. Nothing is changed on disk when this is thrown.
public enum DatabaseOpenError: Error, Equatable {
  /// Not a database, damaged, or failing its integrity check.
  case unreadable(String)
  /// Written by a newer Loci: it holds changes to the schema this version does not know.
  case newerVersion(unknownMigrations: [String])
}
