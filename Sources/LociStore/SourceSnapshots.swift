import Foundation
import GRDB
import LociModel

/// What each source has now (`source_snapshot`, written over on every try) and the numbers it got over
/// time (`source_series`, one row per record per fetch that worked).
extension StoreDatabase {
  /// How long every fetch is kept; older ones are thinned to the last in each hour.
  public static let seriesKeptWhole: Int64 = 7 * 86_400_000

  public func sourceSnapshot(_ source: SourceKey) throws -> SourceSnapshot? {
    switch snapshots.lookup(source) {
    case .hit(let snapshot): return snapshot
    case .absent: return nil
    case .miss: break
    }
    let generation = snapshots.generation()
    let loaded = try queue.read { db in try Self.snapshot(source, in: db) }
    snapshots.storeRead(loaded.map { [source: $0] } ?? [:], requested: [source], ifGeneration: generation)
    return loaded
  }

  /// The snapshots of the sources that have one.
  public func sourceSnapshots(_ sources: Set<SourceKey>) throws -> [SourceKey: SourceSnapshot] {
    guard !sources.isEmpty else { return [:] }
    let generation = snapshots.generation()
    let cached = snapshots.lookup(sources)
    guard !cached.misses.isEmpty else { return cached.hits }
    let byKey = Dictionary(uniqueKeysWithValues: cached.misses.map { ($0.description, $0) })
    let keys = Array(byKey.keys)
    let loaded: [SourceKey: SourceSnapshot] = try queue.read { db in
      let decoder = JSONDecoder()
      var found: [SourceKey: SourceSnapshot] = Dictionary(minimumCapacity: cached.misses.count)
      for start in stride(from: 0, to: keys.count, by: 500) {
        let slice = Array(keys[start..<min(start + 500, keys.count)])
        let marks = slice.map { _ in "?" }.joined(separator: ",")
        let rows = try Row.fetchAll(
          db, sql: "SELECT source, body FROM source_snapshot WHERE source IN (\(marks))",
          arguments: StatementArguments(slice))
        for row in rows {
          let name: String = row["source"]
          let body: String = row["body"]
          if let key = byKey[name],
            let snapshot = try? decoder.decode(SourceSnapshot.self, from: Data(body.utf8))
          {
            found[key] = snapshot
          }
        }
      }
      return found
    }
    snapshots.storeRead(loaded, requested: cached.misses, ifGeneration: generation)
    return cached.hits.merging(loaded) { _, newer in newer }
  }

  /// The `fetched` timestamps of the given sources, served from cache or the covering `source_snapshot_fetched`
  /// index without reading or decoding full snapshot payloads.
  public func sourceFetchedTimes(_ sources: Set<SourceKey>) throws -> [SourceKey: Timestamp] {
    guard !sources.isEmpty else { return [:] }
    let cached = snapshots.lookupFetched(sources)
    guard !cached.misses.isEmpty else { return cached.hits }
    let byKey = Dictionary(uniqueKeysWithValues: cached.misses.map { ($0.description, $0) })
    let keys = Array(byKey.keys)
    let loaded: [SourceKey: Timestamp] = try queue.read { db in
      var found: [SourceKey: Timestamp] = Dictionary(minimumCapacity: cached.misses.count)
      for start in stride(from: 0, to: keys.count, by: 500) {
        let slice = Array(keys[start..<min(start + 500, keys.count)])
        let marks = slice.map { _ in "?" }.joined(separator: ",")
        let rows = try Row.fetchAll(
          db,
          sql: "SELECT source, fetched FROM source_snapshot WHERE source IN (\(marks))",
          arguments: StatementArguments(slice))
        for row in rows {
          let name: String = row["source"]
          let fetched: String? = row["fetched"]
          if let key = byKey[name], let fetched, let timestamp = Timestamp(fetched) {
            found[key] = timestamp
          }
        }
      }
      return found
    }
    return cached.hits.merging(loaded) { _, newer in newer }
  }

  /// Keeps what a fetch got: the snapshot is written over and its failures forgotten, each record's numbers are
  /// added to the series, and the entries not kept before are kept. With `watching`, the source's title, what
  /// is new (entries never seen, or records that changed) waits for watch triage, kept in the same write.
  @discardableResult
  public func recordFetch(
    _ source: SourceKey, records: [String: SourceRecord], state: JSONValue?, at moment: Timestamp,
    entries: [SourceEntry] = [], watching title: String? = nil
  ) throws -> SourceSnapshot {
    let snapshot = SourceSnapshot(fetched: moment, records: records, state: state)
    let body = try MirrorUpdate.json(snapshot)
    let rows = try records.sorted { $0.key < $1.key }.compactMap { record, fields -> (String, String)? in
      let numbers = fields.compactMapValues(\.number)
      return numbers.isEmpty ? nil : (record, try MirrorUpdate.json(numbers))
    }
    let cache = snapshots
    do {
      try queue.write { db in
        let previous = try Self.snapshot(source, in: db)
        let fresh = try Self.recordEntries(source, entries, at: moment, in: db)
        if let title, !fresh.isEmpty || previous?.records != records {
          try Self.keepWatchBatch(
            WatchBatch(source: source, title: title, entries: fresh, previous: previous, snapshot: snapshot), in: db)
        }
        try Self.put(source, body, fetched: moment, in: db)
        for (record, numbers) in rows {
          try db.execute(
            sql: "INSERT INTO source_series (source, record, at, body) VALUES (?, ?, ?, ?)",
            arguments: [source.description, record, moment.description, numbers])
        }
        try Self.thin(source, before: moment.millisecondsSince1970 - Self.seriesKeptWhole, in: db)
        cache.recordWrite(snapshot, for: source)
      }
    } catch {
      cache.invalidate(source)
      throw error
    }
    return snapshot
  }

  /// Notes a try that got nothing: the records stay as they were, and the snapshot is stale; `script` when
  /// its script failed, which counts toward its being broken. `nil` when the source never got anything.
  @discardableResult
  public func recordFailure(_ source: SourceKey, script: SourceProblems? = nil, at moment: Timestamp) throws
    -> SourceSnapshot?
  {
    let cache = snapshots
    do {
      return try queue.write { db in
        guard let failed = try Self.snapshot(source, in: db)?.failed(at: moment, script: script) else { return nil }
        try Self.put(source, try MirrorUpdate.json(failed), fetched: failed.fetched, in: db)
        cache.recordWrite(failed, for: source)
        return failed
      }
    } catch {
      cache.invalidate(source)
      throw error
    }
  }

  /// A number field's values since `since`, oldest first.
  public func sourceSeries(_ source: SourceKey, field: SourceField, since: Timestamp) throws -> [SourcePoint] {
    try queue.read { db in
      try Row.fetchAll(
        db,
        sql: """
          SELECT at, json_extract(body, '$."' || ? || '"') AS value FROM source_series
          WHERE source = ? AND record = ? AND at >= ? ORDER BY at
          """,
        arguments: [field.field, source.description, field.record, since.description]
      ).compactMap { row in
        guard let at = Timestamp(row["at"] as String), let value = row["value"] as Double? else { return nil }
        return SourcePoint(at: at, value: value)
      }
    }
  }

  private static func snapshot(_ source: SourceKey, in db: Database) throws -> SourceSnapshot? {
    try String.fetchOne(db, sql: "SELECT body FROM source_snapshot WHERE source = ?", arguments: [source.description])
      .flatMap { try? decoded(SourceSnapshot.self, $0) }
  }

  private static func put(_ source: SourceKey, _ body: String, fetched: Timestamp, in db: Database) throws {
    try db.execute(
      sql: """
        INSERT INTO source_snapshot (source, body, fetched) VALUES (?, ?, ?)
        ON CONFLICT(source) DO UPDATE SET body = excluded.body, fetched = excluded.fetched
        """,
      arguments: [source.description, body, fetched.description])
  }

  /// Keeps the last row of each record in each hour before `cutoff`.
  private static func thin(_ source: SourceKey, before cutoff: Int64, in db: Database) throws {
    let before = Timestamp(millisecondsSince1970: cutoff).description
    try db.execute(
      sql: """
        DELETE FROM source_series WHERE source = ? AND at < ? AND seq NOT IN (
          SELECT MAX(seq) FROM source_series WHERE source = ? AND at < ? GROUP BY record, substr(at, 1, 13))
        """,
      arguments: [source.description, before, source.description, before])
  }
}
