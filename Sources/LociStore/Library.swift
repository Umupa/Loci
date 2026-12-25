import Foundation
import LociModel

extension Store {
  static let contentFile = "content.md"

  public func item(_ id: EntityID) throws -> Item {
    let file = try itemFolder(id).appending(path: Self.itemFile)
    return try fileCache.item(at: file) { try decodeJSON(Item.self, at: file) }
  }

  /// The text of an article, as stored in `content.md`.
  public func content(of item: EntityID) throws -> String {
    try content(inFolder: itemFolder(item))
  }

  func content(inFolder folder: URL) throws -> String {
    let file = folder.appending(path: Self.contentFile)
    return try fileCache.content(at: file) { try readText(file) }
  }

  /// Makes the item's folder with its `item.json` and `content.md`.
  public func add(_ item: Item, content: String) throws {
    guard !folderExists(holding: item.id, in: libraryFolder, file: Self.itemFile) else {
      throw StoreError.alreadyExists(item.id)
    }
    let folder = libraryFolder.appending(
      path: FolderName.make(for: item.title, id: item.id), directoryHint: .isDirectory)
    let contentURL = folder.appending(path: Self.contentFile)
    let itemURL = folder.appending(path: Self.itemFile)
    try write(Data(content.utf8), to: contentURL)
    try write(Formats.document(item), to: itemURL)
    folderIndex.remember(folder: folder, id: item.id, in: libraryPath)
    fileCache.rememberContent(content, at: contentURL)
    fileCache.rememberItem(item, at: itemURL)
  }

  /// Rewrites `item.json`. The folder keeps its name.
  public func save(_ item: Item) throws {
    let folder = try itemFolder(item.id)
    let itemURL = folder.appending(path: Self.itemFile)
    try write(Formats.document(item), to: itemURL)
    folderIndex.remember(folder: folder, id: item.id, in: libraryPath)
    fileCache.rememberItem(item, at: itemURL)
  }
}
