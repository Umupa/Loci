import Darwin
import Foundation
import LociModel
import Synchronization

/// Folder names are a readable short name plus the id, such as `diao-du-019a8f3c-…`. The name only helps
/// people and agents browse; the id inside the folder's file decides what the folder holds.
enum FolderName {
  static let longestShortName = 40

  static func make(for title: String, id: EntityID) -> String {
    let short = shortName(title)
    return short.isEmpty ? id.description : "\(short)-\(id)"
  }

  static func shortName(_ title: String) -> String {
    let latin = title.applyingTransform(.toLatin, reverse: false) ?? title
    let plain = (latin.applyingTransform(.stripDiacritics, reverse: false) ?? latin).lowercased()
    let words = plain.split { !($0.isASCII && ($0.isLetter || $0.isNumber)) }
    guard let first = words.first else { return "" }
    var name = String(first.prefix(longestShortName))
    for word in words.dropFirst() {
      guard name.count + 1 + word.count <= longestShortName else { break }
      name += "-\(word)"
    }
    return name
  }

  /// The id at the end of a folder name, if the name still ends with one.
  static func id(in name: String) -> EntityID? {
    EntityID(canonical: String(name.suffix(36)))
  }
}

/// Stat-validated in-memory cache mapping item IDs and library folder paths so disk remains the sole authority.
final class FolderIndex: Sendable {
  struct Stamp: Equatable, Sendable {
    let device: Int32
    let inode: UInt64
    let mtimeSec: Int
    let mtimeNsec: Int
    let size: Int64

    static func of(_ path: String) -> Stamp? {
      var info = Darwin.stat()
      guard fstatat(AT_FDCWD, path, &info, 0) == 0 else { return nil }
      return Stamp(
        device: info.st_dev, inode: info.st_ino, mtimeSec: info.st_mtimespec.tv_sec,
        mtimeNsec: info.st_mtimespec.tv_nsec, size: info.st_size)
    }
  }

  private struct Entry: Sendable {
    let folder: URL
    let itemFilePath: String
    let stamp: Stamp
  }

  private struct FolderEntry: Sendable {
    let id: EntityID?
    let stamp: Stamp
  }

  private struct PanelSync: Sendable {
    let source: Stamp
    let shown: Stamp
  }

  private struct State: Sendable {
    var libraryStamp: Stamp?
    var scannedFolders: [URL]?
    var namedFolders: [EntityID: [URL]] = [:]
    var byID: [EntityID: Entry] = [:]
    var byFilePath: [String: FolderEntry] = [:]
    var syncedPanels: [String: PanelSync] = [:]
  }

  private let state = Mutex(State())

  func cachedFolder(for id: EntityID, in libraryPath: String) -> URL? {
    guard let currentLibrary = Stamp.of(libraryPath) else { return nil }
    let candidate: Entry? = state.withLock {
      if $0.libraryStamp != currentLibrary {
        $0.byID.removeAll(keepingCapacity: true)
        $0.scannedFolders = nil
        $0.namedFolders.removeAll(keepingCapacity: true)
        $0.libraryStamp = currentLibrary
        return nil
      }
      return $0.byID[id]
    }
    guard let candidate else { return nil }
    if Stamp.of(candidate.itemFilePath) == candidate.stamp {
      return candidate.folder
    }
    state.withLock {
      if $0.byID[id]?.itemFilePath == candidate.itemFilePath { $0.byID.removeValue(forKey: id) }
      if $0.byFilePath[candidate.itemFilePath]?.stamp == candidate.stamp {
        $0.byFilePath.removeValue(forKey: candidate.itemFilePath)
      }
    }
    return nil
  }

  func librarySnapshot(in libraryPath: String, scan: () -> [URL]) -> (folders: [URL], named: [EntityID: [URL]]) {
    guard let currentLibrary = Stamp.of(libraryPath) else {
      let folders = scan()
      return (folders, Self.groupByName(folders))
    }
    let hit: ([URL], [EntityID: [URL]])? = state.withLock {
      if $0.libraryStamp == currentLibrary, let folders = $0.scannedFolders {
        return (folders, $0.namedFolders)
      }
      return nil
    }
    if let hit { return hit }
    let folders = scan()
    let named = Self.groupByName(folders)
    let afterScan = Stamp.of(libraryPath)
    if afterScan == currentLibrary {
      state.withLock {
        if $0.libraryStamp != currentLibrary {
          $0.byID.removeAll(keepingCapacity: true)
          $0.libraryStamp = currentLibrary
        }
        $0.scannedFolders = folders
        $0.namedFolders = named
      }
    }
    return (folders, named)
  }

  private static func groupByName(_ folders: [URL]) -> [EntityID: [URL]] {
    var grouped: [EntityID: [URL]] = Dictionary(minimumCapacity: folders.count)
    for folder in folders {
      if let id = FolderName.id(in: folder.lastPathComponent) {
        grouped[id, default: []].append(folder)
      }
    }
    return grouped
  }

  func cachedID(atFilePath path: String) -> (found: Bool, id: EntityID?, stamp: Stamp?) {
    guard let current = Stamp.of(path) else {
      state.withLock { _ = $0.byFilePath.removeValue(forKey: path) }
      return (true, nil, nil)
    }
    let cached = state.withLock { $0.byFilePath[path] }
    if let cached, cached.stamp == current {
      return (true, cached.id, current)
    }
    return (false, nil, current)
  }

  func remember(folder: URL, itemFilePath: String, id: EntityID?, stamp: Stamp, libraryPath: String?) {
    let libraryStamp = libraryPath.flatMap(Stamp.of)
    state.withLock {
      $0.byFilePath[itemFilePath] = FolderEntry(id: id, stamp: stamp)
      if let id, let libraryStamp {
        if $0.libraryStamp != libraryStamp {
          $0.byID.removeAll(keepingCapacity: true)
          $0.scannedFolders = nil
          $0.namedFolders.removeAll(keepingCapacity: true)
          $0.libraryStamp = libraryStamp
        }
        $0.byID[id] = Entry(folder: folder, itemFilePath: itemFilePath, stamp: stamp)
      }
    }
  }

  func remember(folder: URL, id: EntityID, in libraryPath: String) {
    let canonical = Self.canonical(folder)
    let path = canonical.appending(path: Store.itemFile).path(percentEncoded: false)
    guard let stamp = Stamp.of(path) else { return }
    remember(folder: canonical, itemFilePath: path, id: id, stamp: stamp, libraryPath: libraryPath)
  }

  private static func canonical(_ folder: URL) -> URL {
    let path = folder.path(percentEncoded: false)
    guard let resolved = realpath(path, nil) else { return folder }
    defer { free(resolved) }
    return URL(filePath: String(cString: resolved), directoryHint: .isDirectory)
  }

  func panelSynced(sourcePath: String, shownPath: String) -> Bool {
    guard let synced = state.withLock({ $0.syncedPanels[shownPath] }),
      Stamp.of(sourcePath) == synced.source, Stamp.of(shownPath) == synced.shown
    else { return false }
    return true
  }

  func rememberPanelSynced(sourcePath: String, shownPath: String) {
    guard let source = Stamp.of(sourcePath), let shown = Stamp.of(shownPath) else { return }
    state.withLock { $0.syncedPanels[shownPath] = PanelSync(source: source, shown: shown) }
  }
}

private struct IdentifiedFile: Decodable {
  let id: EntityID
}

extension Store {
  static let itemFile = "item.json"

  var libraryPath: String { libraryFolder.path(percentEncoded: false) }

  /// The folder holding the item's `item.json` and its content.
  public func itemFolder(_ id: EntityID) throws -> URL {
    if let cached = folderIndex.cachedFolder(for: id, in: libraryPath) { return cached }
    return try folder(holding: id, in: libraryFolder, file: Self.itemFile)
  }

  /// Reads the current items by id, skipping any that are missing or unreadable.
  public func items(withIDs ids: Set<EntityID>) -> [EntityID: Item] {
    guard !ids.isEmpty else { return [:] }
    let libPath = libraryPath
    var pending = ids
    var items: [EntityID: Item] = [:]
    let decoder = JSONDecoder()
    for id in ids {
      if let folder = folderIndex.cachedFolder(for: id, in: libPath),
        let found = identifiedItem(in: folder, decoder: decoder), found.id == id
      {
        pending.remove(id)
        items[id] = found.item
      }
    }
    guard !pending.isEmpty else { return items }
    let folders = subfolders(of: libraryFolder)
    for folder in folders {
      if pending.isEmpty { break }
      guard let id = FolderName.id(in: folder.lastPathComponent), pending.contains(id),
        let found = identifiedItem(in: folder, decoder: decoder), found.id == id
      else { continue }
      folderIndex.remember(folder: folder, id: id, in: libPath)
      pending.remove(id)
      items[id] = found.item
    }
    for folder in folders {
      if pending.isEmpty { break }
      guard let found = identifiedItem(in: folder, decoder: decoder), pending.remove(found.id) != nil else { continue }
      folderIndex.remember(folder: folder, id: found.id, in: libPath)
      items[found.id] = found.item
    }
    return items
  }

  private func identifiedItem(in folder: URL, decoder: JSONDecoder) -> (id: EntityID, item: Item?)? {
    guard let data = try? read(folder.appending(path: Self.itemFile)) else { return nil }
    if let item = try? decoder.decode(Item.self, from: data) { return (item.id, item) }
    guard let identified = try? decoder.decode(IdentifiedFile.self, from: data) else { return nil }
    return (identified.id, nil)
  }

  /// The id written in an item's folder, even when the rest of the file is invalid.
  func id(ofFolder folder: URL) -> EntityID? {
    let fileURL = folder.appending(path: Self.itemFile)
    let path = fileURL.path(percentEncoded: false)
    let lookup = folderIndex.cachedID(atFilePath: path)
    if lookup.found {
      return lookup.id
    }
    let decoded = (try? read(fileURL)).flatMap { (try? JSONDecoder().decode(IdentifiedFile.self, from: $0))?.id }
    if let stamp = lookup.stamp {
      folderIndex.remember(folder: folder, itemFilePath: path, id: decoded, stamp: stamp, libraryPath: nil)
    }
    return decoded
  }

  func folderExists(holding id: EntityID, in parent: URL, file: String) -> Bool {
    if parent == libraryFolder, file == Self.itemFile, folderIndex.cachedFolder(for: id, in: libraryPath) != nil {
      return true
    }
    return (try? folder(holding: id, in: parent, file: file)) != nil
  }

  /// The folder whose file holds `id`. When none does, but a folder named for the id has a file that
  /// cannot be read, that file's problem is thrown rather than `notFound`: the item is still
  /// there, only broken, and whoever asked should hear why.
  private func folder(holding id: EntityID, in parent: URL, file: String) throws -> URL {
    let isLibrary = parent == libraryFolder && file == Self.itemFile
    let folders: [URL]
    let named: [URL]
    if isLibrary {
      let snapshot = folderIndex.librarySnapshot(in: libraryPath) { subfolders(of: parent) }
      folders = snapshot.folders
      named = snapshot.named[id] ?? []
    } else {
      folders = subfolders(of: parent)
      named = folders.filter { FolderName.id(in: $0.lastPathComponent) == id }
    }
    for folder in named where self.id(ofFolder: folder) == id {
      if isLibrary { folderIndex.remember(folder: folder, id: id, in: libraryPath) }
      return folder
    }
    for folder in folders where FolderName.id(in: folder.lastPathComponent) != id {
      if self.id(ofFolder: folder) == id {
        if isLibrary { folderIndex.remember(folder: folder, id: id, in: libraryPath) }
        return folder
      }
    }
    for folder in named {
      _ = try decodeJSON(IdentifiedFile.self, at: folder.appending(path: file))
    }
    throw StoreError.notFound(id.description)
  }
}
