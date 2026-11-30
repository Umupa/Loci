import Foundation
import LociModel

extension MachineFolder {
  /// What this device keeps of one Mac's library to use while that Mac is offline, forgotten with the Mac.
  public func offline(on machine: MachineID) -> FolderOffline {
    FolderOffline(folder: self, root: cacheFolder(of: machine).appending(path: "Offline", directoryHint: .isDirectory))
  }
}

/// The items kept on this device for one Mac: a list of them, and each item's media beside it named by the item.
/// An unreadable list keeps nothing.
public struct FolderOffline: OfflineShelf {
  let folder: MachineFolder
  let root: URL

  private var listFile: URL { root.appending(path: "kept.json") }

  public func kept() -> Set<EntityID> {
    folder.read(listFile).flatMap { try? JSONDecoder().decode(Set<EntityID>.self, from: $0) } ?? []
  }

  public func keep(_ item: EntityID) throws {
    try save(kept().union([item]))
  }

  public func keepMedia(
    _ item: EntityID, fileExtension: String, pieces: AsyncThrowingStream<Data, any Error>
  ) async throws {
    try await folder.write(pieces, to: root.appending(path: "\(item).\(fileExtension)"))
    try keep(item)
  }

  public func remove(_ item: EntityID) throws {
    for file in folder.files(in: root) where file.deletingPathExtension().lastPathComponent == item.description {
      try folder.remove(file)
    }
    try save(kept().subtracting([item]))
  }

  public func media(of item: EntityID) -> LocalFile? {
    folder.files(in: root)
      .first { $0.deletingPathExtension().lastPathComponent == item.description && $0.pathExtension != "json" }
      .map(LocalFile.init)
  }

  private func save(_ items: Set<EntityID>) throws {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    try folder.write(encoder.encode(items.sorted { $0.description < $1.description }), to: listFile)
  }
}
