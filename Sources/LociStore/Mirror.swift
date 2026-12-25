import Foundation
import GRDB
import LociModel

extension StoreDatabase {
  /// Replaces every mirror and the search index with what the files say now.
  ///
  /// Safe at any time: the result depends only on the files, so rebuilding twice, or rebuilding after
  /// following changes one by one, gives the same tables.
  @discardableResult
  public func rebuild(from store: Store) throws -> [FileProblem] {
    let read = readMirrors(from: store)
    try replaceMirrors(with: read.updates)
    return read.problems
  }

  /// Incrementally reconciles the mirror tables against disk, reading and rewriting only added, removed,
  /// or modified items and notes while skipping unchanged files.
  @discardableResult
  public func sync(from store: Store) throws -> [FileProblem] {
    try syncReportingUpdates(from: store).problems
  }

  func syncReportingUpdates(from store: Store) throws -> (problems: [FileProblem], updated: Int) {
    let existing = try readMirrorState()
    var problems: [FileProblem] = []
    var updates: [MirrorUpdate] = []
    collectItemUpdates(from: store, existing: existing, problems: &problems, updates: &updates)
    collectNoteUpdates(from: store, existing: existing, problems: &problems, updates: &updates)
    if !updates.isEmpty {
      try queue.write { db in
        for update in updates { try update.write(db) }
      }
    }
    return (problems, updates.count)
  }

  /// Everything a rebuild writes, read from the files. Reading and writing are separate steps so the
  /// order of a rebuild against concurrent changes can be tested.
  func readMirrors(from store: Store) -> (updates: [MirrorUpdate], problems: [FileProblem]) {
    let snapshot = store.load()
    let updates =
      snapshot.items.map { item in
        let folder = snapshot.itemFolders[item.id] ?? (try? store.itemFolder(item.id))
        return MirrorUpdate.item(
          item.id, item,
          content: Self.text(of: item) {
            if let folder { return try store.content(inFolder: folder) }
            return try store.content(of: item.id)
          },
          stamp: folder.flatMap(Self.itemStamp(inFolder:)))
      }
      + snapshot.notes.map { content, notes in
        MirrorUpdate.notes(content, notes, stamp: Self.notesStamp(on: content, in: store))
      }
    return (updates, snapshot.problems)
  }

  func replaceMirrors(with updates: [MirrorUpdate]) throws {
    try queue.write { db in
      for table in Schema.mirrorTables { try db.execute(sql: "DELETE FROM \(table)") }
      for update in updates { try update.write(db) }
    }
  }

  /// Updates only the rows the changes touch.
  @discardableResult
  public func apply(_ changes: Set<ContentChange>, from store: Store) throws -> [FileProblem] {
    if changes.contains(.everything) { return try rebuild(from: store) }
    var problems: [FileProblem] = []
    var updates: [MirrorUpdate] = []
    for change in changes {
      switch change {
      case .item(let id):
        let item = Self.item(id, in: store, problems: &problems)
        let folder = item == nil ? nil : (try? store.itemFolder(id))
        let content = item.flatMap { current in
          Self.text(of: current) {
            if let folder { return try store.content(inFolder: folder) }
            return try store.content(of: id)
          }
        }
        updates.append(.item(id, item, content: content, stamp: folder.flatMap(Self.itemStamp(inFolder:))))
      case .notes(let content):
        let notes = store.notes(on: content)
        problems += notes.problems
        updates.append(.notes(content, notes.value, stamp: Self.notesStamp(on: content, in: store)))
      case .everything, .reading, .job, .media, .follows, .itemMedia, .translation, .chat:
        continue
      }
    }
    try queue.write { db in
      for update in updates { try update.write(db) }
    }
    return problems
  }

  private struct MirrorState {
    let stamps: [String: String]
    let itemIDs: Set<EntityID>
    let noteContents: Set<ContentRef>
  }

  private func readMirrorState() throws -> MirrorState {
    try queue.read { db in
      var stamps: [String: String] = [:]
      for row in try Row.fetchAll(db, sql: "SELECT owner, stamp FROM mirror_stamp") {
        let owner: String = row["owner"]
        let stamp: String = row["stamp"]
        stamps[owner] = stamp
      }
      var itemIDs: Set<EntityID> = []
      for raw in try String.fetchAll(db, sql: "SELECT id FROM item") {
        if let id = EntityID(canonical: raw) { itemIDs.insert(id) }
      }
      var noteContents: Set<ContentRef> = []
      for raw in try String.fetchAll(db, sql: "SELECT DISTINCT content FROM note") {
        if let content = ContentKey.content(raw) { noteContents.insert(content) }
      }
      return MirrorState(stamps: stamps, itemIDs: itemIDs, noteContents: noteContents)
    }
  }

  private func collectItemUpdates(
    from store: Store, existing: MirrorState, problems: inout [FileProblem], updates: inout [MirrorUpdate]
  ) {
    var byNamedID: [EntityID: [(folder: URL, stamp: String)]] = [:]
    var unnamed: [(folder: URL, stamp: String)] = []
    for folder in store.subfolders(of: store.libraryFolder) {
      guard let stamp = Self.itemStamp(inFolder: folder) else { continue }
      if let id = FolderName.id(in: folder.lastPathComponent) {
        byNamedID[id, default: []].append((folder, stamp))
      } else {
        unnamed.append((folder, stamp))
      }
    }

    var unchanged: [EntityID: (folder: URL, stamp: String)] = [:]
    var toRead: [(folder: URL, stamp: String)] = unnamed
    for (id, entries) in byNamedID {
      if entries.count == 1, existing.itemIDs.contains(id),
        existing.stamps[ContentKey.key(.item(id))] == entries[0].stamp
      {
        unchanged[id] = entries[0]
      } else {
        toRead.append(contentsOf: entries)
      }
    }

    var decoded: [(item: Item, folder: URL, stamp: String)] = []
    var index = 0
    while index < toRead.count {
      let entry = toRead[index]
      index += 1
      do {
        let item = try store.decodeJSON(Item.self, at: entry.folder.appending(path: Store.itemFile))
        if let skipped = unchanged.removeValue(forKey: item.id) {
          toRead.append(skipped)
        }
        decoded.append((item, entry.folder, entry.stamp))
      } catch StoreError.notFound {
        continue
      } catch {
        let owner = store.id(ofFolder: entry.folder) ?? FolderName.id(in: entry.folder.lastPathComponent)
        problems.append(store.problem(at: entry.folder, error).attributed(to: owner.map(FileProblem.Subject.item)))
      }
    }

    let preferred = decoded.sorted { lhs, rhs in
      let lhsNamed = FolderName.id(in: lhs.folder.lastPathComponent) == lhs.item.id
      let rhsNamed = FolderName.id(in: rhs.folder.lastPathComponent) == rhs.item.id
      return lhsNamed != rhsNamed ? lhsNamed : lhs.folder.lastPathComponent < rhs.folder.lastPathComponent
    }
    var seen = Set(unchanged.keys)
    var kept: [(item: Item, folder: URL, stamp: String)] = []
    for entry in preferred {
      if seen.insert(entry.item.id).inserted {
        kept.append(entry)
      } else {
        problems.append(
          FileProblem(
            path: store.relativePath(of: entry.folder), kind: .duplicateID,
            reason: "another folder already holds \(entry.item.id)", subject: .item(entry.item.id)))
      }
    }

    for entry in kept {
      let owner = ContentKey.key(.item(entry.item.id))
      if existing.itemIDs.contains(entry.item.id), existing.stamps[owner] == entry.stamp {
        continue
      }
      let content = Self.text(of: entry.item) { try store.content(inFolder: entry.folder) }
      updates.append(.item(entry.item.id, entry.item, content: content, stamp: entry.stamp))
    }

    var staleItemIDs = existing.itemIDs
    for owner in existing.stamps.keys {
      if case .item(let id) = ContentKey.content(owner) { staleItemIDs.insert(id) }
    }
    staleItemIDs.subtract(seen)
    for id in staleItemIDs {
      updates.append(.item(id, nil, content: nil, stamp: nil))
    }
  }

  private func collectNoteUpdates(
    from store: Store, existing: MirrorState, problems: inout [FileProblem], updates: inout [MirrorUpdate]
  ) {
    let files = store.files(
      in: store.notesFolder.appending(path: Store.libraryNotesFolder), withExtension: "jsonl")
    var live: Set<ContentRef> = []
    for file in files {
      guard let itemID = EntityID(canonical: file.deletingPathExtension().lastPathComponent) else { continue }
      let content = ContentRef.item(itemID)
      live.insert(content)
      let owner = ContentKey.notes(content)
      let stamp = Self.notesStamp(on: content, in: store)
      if let stamp, existing.stamps[owner] == stamp { continue }
      let loaded = store.notes(on: content)
      problems += loaded.problems
      updates.append(.notes(content, loaded.value, stamp: stamp))
    }

    var staleNotes = existing.noteContents
    for owner in existing.stamps.keys where owner.hasPrefix("notes/") {
      if let content = ContentKey.content(String(owner.dropFirst(6))) {
        staleNotes.insert(content)
      }
    }
    staleNotes.subtract(live)
    for content in staleNotes {
      updates.append(.notes(content, [], stamp: nil))
    }
  }

  private static func item(_ id: EntityID, in store: Store, problems: inout [FileProblem]) -> Item? {
    do {
      return try store.item(id)
    } catch StoreError.invalid(let problem) {
      problems.append(problem.attributed(to: .item(id)))
      return nil
    } catch {
      return nil
    }
  }

  private static func text(of item: Item, reading content: () throws -> String) -> String? {
    switch item.kind {
    case .article, .paper: try? content()
    case .video, .audio, .repository, .book: nil
    }
  }

  private static func itemStamp(inFolder folder: URL) -> String? {
    let itemPath = folder.appending(path: Store.itemFile).path(percentEncoded: false)
    guard let itemStat = FolderIndex.Stamp.of(itemPath) else { return nil }
    let contentPath = folder.appending(path: Store.contentFile).path(percentEncoded: false)
    let contentStat = FolderIndex.Stamp.of(contentPath)
    return "i:\(stampText(itemStat))|c:\(stampText(contentStat))"
  }

  private static func notesStamp(on content: ContentRef, in store: Store) -> String? {
    let path = store.notesFile(on: content).path(percentEncoded: false)
    guard let stat = FolderIndex.Stamp.of(path) else { return nil }
    return "n:\(stampText(stat))"
  }

  private static func stampText(_ stamp: FolderIndex.Stamp?) -> String {
    guard let stamp else { return "-" }
    return "\(stamp.device):\(stamp.inode):\(stamp.mtimeSec):\(stamp.mtimeNsec):\(stamp.size)"
  }
}
