import Foundation
import GRDB
import LociModel
import Synchronization

/// Decoded-document cache keyed by row key and raw JSON payload so reader queries stay snapshot-accurate while
/// skipping repeated JSON decoding across unchanged items and notes.
final class QueryCache: Sendable {
  private struct State: Sendable {
    var items: [String: (raw: String, value: Item)] = [:]
    var notes: [String: (raws: [String], values: [Note])] = [:]
  }

  private static let itemCapacity = 4096
  private static let noteContentCapacity = 256
  private let state = Mutex(State())

  func decodeItems(_ rows: [(id: String, document: String)], using decoder: JSONDecoder) throws -> [Item] {
    let cachedSnapshot = state.withLock { $0.items }
    var results: [Item] = []
    results.reserveCapacity(rows.count)
    var additions: [(String, String, Item)] = []
    for (id, document) in rows {
      if let hit = cachedSnapshot[id], hit.raw == document {
        results.append(hit.value)
      } else {
        let decoded = try decoder.decode(Item.self, from: Data(document.utf8))
        results.append(decoded)
        additions.append((id, document, decoded))
      }
    }
    if !additions.isEmpty {
      state.withLock {
        if $0.items.count + additions.count > Self.itemCapacity {
          $0.items.removeAll(keepingCapacity: true)
        }
        for (id, raw, item) in additions {
          $0.items[id] = (raw, item)
        }
      }
    }
    return results
  }

  func decodeItemMap(_ rows: [(id: String, document: String)], using decoder: JSONDecoder) -> [EntityID: Item] {
    let cachedSnapshot = state.withLock { $0.items }
    var found: [EntityID: Item] = Dictionary(minimumCapacity: rows.count)
    var additions: [(String, String, Item)] = []
    for (id, document) in rows {
      if let hit = cachedSnapshot[id], hit.raw == document {
        found[hit.value.id] = hit.value
      } else if let decoded = try? decoder.decode(Item.self, from: Data(document.utf8)) {
        found[decoded.id] = decoded
        additions.append((id, document, decoded))
      }
    }
    if !additions.isEmpty {
      state.withLock {
        if $0.items.count + additions.count > Self.itemCapacity {
          $0.items.removeAll(keepingCapacity: true)
        }
        for (id, raw, item) in additions {
          $0.items[id] = (raw, item)
        }
      }
    }
    return found
  }

  func decodeNotes(for key: String, documents: [String], using decoder: JSONDecoder) throws -> [Note] {
    if let hit = state.withLock({ $0.notes[key] }), hit.raws == documents {
      return hit.values
    }
    let decoded: [Note] = try documents.compactMap { document in
      guard case .saved(let note) = try decoder.decode(NoteEntry.self, from: Data(document.utf8)) else {
        return nil
      }
      return note
    }
    state.withLock {
      if $0.notes.count >= Self.noteContentCapacity, $0.notes[key] == nil {
        $0.notes.removeAll(keepingCapacity: true)
      }
      $0.notes[key] = (documents, decoded)
    }
    return decoded
  }
}

extension StoreDatabase {
  /// The notes on one piece of content, in the order they were first saved.
  public func notes(on content: ContentRef) throws -> [Note] {
    let key = ContentKey.key(content)
    let documents = try queue.read { db in
      let statement = try db.cachedStatement(sql: "SELECT document FROM note WHERE content = ? ORDER BY position")
      return try String.fetchAll(statement, arguments: [key])
    }
    return try queryCache.decodeNotes(for: key, documents: documents, using: JSONDecoder())
  }
}

extension StoreDatabase {
  /// Every item, newest first.
  public func items() throws -> [Item] {
    let rows: [(id: String, document: String)] = try queue.read { db in
      let statement = try db.cachedStatement(sql: "SELECT id, document FROM item ORDER BY id DESC")
      var collected: [(id: String, document: String)] = []
      let cursor = try Row.fetchCursor(statement)
      while let row = try cursor.next() {
        collected.append((row[0], row[1]))
      }
      return collected
    }
    return try queryCache.decodeItems(rows, using: JSONDecoder())
  }

  /// Mirrored items matching `ids`, fetched in one batched query.
  public func items(withIDs ids: Set<EntityID>) throws -> [EntityID: Item] {
    guard !ids.isEmpty else { return [:] }
    let keys = ids.map(\.description)
    let rows: [(id: String, document: String)] = try queue.read { db in
      var collected: [(id: String, document: String)] = []
      collected.reserveCapacity(ids.count)
      for start in stride(from: 0, to: keys.count, by: 500) {
        let slice = Array(keys[start..<min(start + 500, keys.count)])
        let marks = slice.map { _ in "?" }.joined(separator: ",")
        let statement = try db.cachedStatement(sql: "SELECT id, document FROM item WHERE id IN (\(marks))")
        let cursor = try Row.fetchCursor(statement, arguments: StatementArguments(slice))
        while let row = try cursor.next() {
          collected.append((row[0], row[1]))
        }
      }
      return collected
    }
    return queryCache.decodeItemMap(rows, using: JSONDecoder())
  }

  /// Titles of every mirrored item without decoding full item documents.
  public func itemTitles() throws -> [EntityID: String] {
    try queue.read { db in
      let statement = try db.cachedStatement(sql: "SELECT id, title FROM item")
      var titles: [EntityID: String] = [:]
      let cursor = try Row.fetchCursor(statement)
      while let row = try cursor.next() {
        let id: String = row[0]
        let title: String = row[1]
        if let parsed = EntityID(canonical: id) { titles[parsed] = title }
      }
      return titles
    }
  }
}
