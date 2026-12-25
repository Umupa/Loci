import Foundation
import LociModel

/// Turns changed paths into `ContentChange`s.
///
/// It remembers which id each folder held, so a folder that was deleted or renamed away can still be
/// named. This memory belongs to one watcher; nothing else reads or changes it.
struct ChangeMap {
  private var folders: [String: EntityID]

  init(folders: [String: EntityID]) {
    self.folders = folders
  }

  /// `identify` reads the id written in a folder (`library/<name>`), or returns `nil` when it cannot.
  mutating func changes(at relativePaths: [String], identify: (String) -> EntityID?) -> Set<ContentChange> {
    var result: Set<ContentChange> = []
    for path in relativePaths {
      result.formUnion(changes(at: path, identify: identify))
    }
    return result
  }

  private mutating func changes(at path: String, identify: (String) -> EntityID?) -> [ContentChange] {
    let parts = path.split(separator: "/").map(String.init)
    guard parts.count >= 2, !Self.isIgnored(parts) else { return [] }
    let rest = Array(parts.dropFirst(2))
    switch parts[0] {
    case "library":
      return libraryChanges(folder: "library/\(parts[1])", rest: rest, identify: identify)
    case "notes":
      return Self.notes(Array(parts.dropFirst())).map { [.notes($0)] } ?? []
    default:
      return []
    }
  }

  private mutating func libraryChanges(
    folder: String, rest: [String], identify: (String) -> EntityID?
  ) -> [ContentChange] {
    guard let kind = Self.classifyItemFile(rest) else { return [] }
    let itemID = id(ofFolder: folder, identify: identify)
    switch kind {
    case .folder:
      return itemID.map { [.item($0)] } ?? []
    case .itemMeta:
      return itemID.map { [.item($0)] } ?? [.everything]
    case .translation:
      return itemID.map { [.translation($0)] } ?? []
    case .mediaFile:
      return itemID.map { [.itemMedia($0), .media] } ?? []
    case .itemMedia:
      return itemID.map { [.itemMedia($0)] } ?? []
    case .chat:
      return itemID.map { [.chat($0)] } ?? []
    }
  }

  private enum ItemFileKind {
    case folder
    case itemMeta
    case translation
    case mediaFile
    case itemMedia
    case chat
  }

  private static func isIgnored(_ parts: [String]) -> Bool {
    parts.contains { part in
      part.hasPrefix(".") || part.hasSuffix(".tmp") || part == "Icon\r"
    }
  }

  /// Classifies files under `library/<folder>/` by how they affect mirrors and subscriptions.
  private static func classifyItemFile(_ rest: [String]) -> ItemFileKind? {
    switch rest.count {
    case 0:
      return .folder
    case 1:
      let name = rest[0]
      if name == Store.itemFile || name == Store.contentFile { return .itemMeta }
      if name == Store.chatFile { return .chat }
      if [Store.pdfFile, Store.transcriptFile, Store.outlineFile, Store.keyPointsFile].contains(name) {
        return .itemMedia
      }
      let nsName = name as NSString
      let ext = nsName.pathExtension
      guard !ext.isEmpty else { return nil }
      let stem = nsName.deletingPathExtension
      if stem == Store.mediaName { return .mediaFile }
      if stem == Store.coverName { return .itemMedia }
      return nil
    case 2:
      if rest[0] == Store.translationsFolder && rest[1].hasSuffix(".json") { return .translation }
      if rest[0] == Store.imagesFolder { return .itemMedia }
      return nil
    default:
      return nil
    }
  }

  private static func notes(_ parts: [String]) -> ContentRef? {
    guard let file = parts.last, file.hasSuffix(".jsonl") else { return nil }
    guard parts.count == 2, parts[0] == Store.libraryNotesFolder else { return nil }
    return EntityID(canonical: String(file.dropLast(6))).map(ContentRef.item)
  }

  private mutating func id(ofFolder folder: String, identify: (String) -> EntityID?) -> EntityID? {
    if let id = identify(folder) {
      folders[folder] = id
      return id
    }
    return folders[folder] ?? FolderName.id(in: String(folder.split(separator: "/").last ?? ""))
  }
}
