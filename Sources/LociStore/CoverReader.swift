import Foundation
import LociModel

/// Reads current covers, using stat-validated folder and cover file stamps so disk stays authoritative while
/// repeated gallery, list, and remote cover reads hit memory without rescanning directories.
public actor CoverReader {
  private struct CachedCover {
    var folder: URL
    var folderPath: String
    var folderStamp: FolderIndex.Stamp?
    var coverPath: String?
    var coverStamp: FolderIndex.Stamp?
    var data: Data?

    var bytes: Int { data?.count ?? 0 }
  }

  private let store: Store
  private let countLimit: Int
  private let byteLimit: Int
  private var folders: [EntityID: URL]?
  private var cache: [EntityID: CachedCover] = [:]
  private var order: [EntityID] = []
  private var totalBytes = 0

  public init(_ store: Store, countLimit: Int = 128, byteLimit: Int = 32 * 1024 * 1024) {
    self.store = store
    self.countLimit = countLimit
    self.byteLimit = byteLimit
  }

  public func cover(of item: EntityID) throws -> Data? {
    if var entry = cache[item], store.id(ofFolder: entry.folder) == item {
      let currentFolderStamp = FolderIndex.Stamp.of(entry.folderPath)
      if currentFolderStamp != nil, currentFolderStamp == entry.folderStamp {
        if let coverPath = entry.coverPath {
          if let expected = entry.coverStamp, FolderIndex.Stamp.of(coverPath) == expected {
            touch(item)
            return entry.data
          }
        } else {
          touch(item)
          return nil
        }
      } else if let coverPath = entry.coverPath, let expected = entry.coverStamp,
        let actualCoverFile = try? store.coverFile(of: item),
        actualCoverFile.path(percentEncoded: false) == coverPath,
        FolderIndex.Stamp.of(coverPath) == expected
      {
        entry.folderStamp = currentFolderStamp
        cache[item] = entry
        touch(item)
        return entry.data
      }
    }

    let folder = try resolveFolder(of: item)
    let folderPath = folder.path(percentEncoded: false)
    let folderStamp = FolderIndex.Stamp.of(folderPath)
    if let coverURL = try store.coverFile(of: item) {
      let coverPath = coverURL.path(percentEncoded: false)
      let data = try Data(contentsOf: coverURL)
      let coverStamp = FolderIndex.Stamp.of(coverPath)
      remember(
        CachedCover(
          folder: folder, folderPath: folderPath, folderStamp: folderStamp,
          coverPath: coverPath, coverStamp: coverStamp, data: data),
        for: item)
      return data
    }
    remember(
      CachedCover(
        folder: folder, folderPath: folderPath, folderStamp: folderStamp,
        coverPath: nil, coverStamp: nil, data: nil),
      for: item)
    return nil
  }

  private func resolveFolder(of item: EntityID) throws -> URL {
    if folders == nil {
      folders = Dictionary(
        store.subfolders(of: store.libraryFolder).compactMap { folder in
          FolderName.id(in: folder.lastPathComponent).map { ($0, folder) }
        }, uniquingKeysWith: { first, _ in first })
    }
    if let hint = folders?[item], store.id(ofFolder: hint) == item {
      return hint
    }
    folders?[item] = nil
    let folder = try store.itemFolder(item)
    folders?[item] = folder
    return folder
  }

  private func touch(_ item: EntityID) {
    if order.last == item { return }
    order.removeAll { $0 == item }
    order.append(item)
  }

  private func remember(_ entry: CachedCover, for item: EntityID) {
    if let previous = cache.updateValue(entry, forKey: item) {
      totalBytes -= previous.bytes
    }
    totalBytes += entry.bytes
    touch(item)
    while cache.count > countLimit || totalBytes > byteLimit, let oldest = order.first, cache.count > 1 {
      order.removeFirst()
      if let evicted = cache.removeValue(forKey: oldest) {
        totalBytes -= evicted.bytes
      }
    }
  }
}
