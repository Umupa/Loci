import Foundation
import GRDB
import LociModel

extension StoreDatabase {
  /// The notes on one piece of content, in the order they were first saved.
  public func notes(on content: ContentRef) throws -> [Note] {
    try queue.read { db in
      let decoder = JSONDecoder()
      return try String.fetchAll(
        db, sql: "SELECT document FROM note WHERE content = ? ORDER BY position",
        arguments: [ContentKey.key(content)]
      ).compactMap { document in
        guard case .saved(let note) = try decoder.decode(NoteEntry.self, from: Data(document.utf8)) else {
          return nil
        }
        return note
      }
    }
  }
}

extension StoreDatabase {
  /// Every item, newest first.
  public func items() throws -> [Item] {
    try documents(Item.self, sql: "SELECT document FROM item ORDER BY id DESC")
  }

  /// Mirrored items matching `ids`, fetched in one batched query.
  public func items(withIDs ids: Set<EntityID>) throws -> [EntityID: Item] {
    guard !ids.isEmpty else { return [:] }
    let keys = ids.map(\.description)
    return try queue.read { db in
      let decoder = JSONDecoder()
      var found: [EntityID: Item] = Dictionary(minimumCapacity: ids.count)
      for start in stride(from: 0, to: keys.count, by: 500) {
        let slice = Array(keys[start..<min(start + 500, keys.count)])
        let marks = slice.map { _ in "?" }.joined(separator: ",")
        let rows = try String.fetchAll(
          db, sql: "SELECT document FROM item WHERE id IN (\(marks))", arguments: StatementArguments(slice))
        for document in rows {
          if let item = try? decoder.decode(Item.self, from: Data(document.utf8)) {
            found[item.id] = item
          }
        }
      }
      return found
    }
  }

  /// Titles of every mirrored item without decoding full item documents.
  public func itemTitles() throws -> [EntityID: String] {
    try queue.read { db in
      var titles: [EntityID: String] = [:]
      for row in try Row.fetchAll(db, sql: "SELECT id, title FROM item") {
        let id: String = row["id"]
        let title: String = row["title"]
        if let parsed = EntityID(canonical: id) { titles[parsed] = title }
      }
      return titles
    }
  }

  private func documents<Value: Decodable>(_ type: Value.Type, sql: String) throws -> [Value] {
    try queue.read { db in
      let decoder = JSONDecoder()
      return try String.fetchAll(db, sql: sql).map { try decoder.decode(type, from: Data($0.utf8)) }
    }
  }
}
