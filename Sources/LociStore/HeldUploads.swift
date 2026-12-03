import Foundation
import LociModel

/// Bytes made on this Mac and handed to a command, such as a pasted picture, kept as a file until the command
/// takes them. Whatever a command never took is cleared when Loci next starts.
extension Store {
  static let heldUploadsFolder = ".uploads"

  var heldUploads: URL { root.appending(path: Self.heldUploadsFolder, directoryHint: .isDirectory) }

  /// A file holding `bytes`, named `name` in a folder of its own.
  public func holdUpload(_ bytes: Data, named name: String, id: EntityID) throws -> URL {
    let file = heldUploads.appending(path: id.description).appending(path: try Self.plainName(name))
    try write(bytes, to: file)
    return file
  }

  /// Lets go of a held file once its command has what it needs from it; a file elsewhere is left as it is.
  public func letGoOfUpload(_ file: URL) {
    let folder = file.deletingLastPathComponent()
    guard folder.deletingLastPathComponent().standardizedFileURL == heldUploads.standardizedFileURL else { return }
    try? FileManager.default.removeItem(at: folder)
  }

  public func clearHeldUploads() {
    try? FileManager.default.removeItem(at: heldUploads)
  }
}
