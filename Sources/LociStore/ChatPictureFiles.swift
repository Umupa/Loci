import Foundation
import LociModel

/// The pictures sent in conversations. The main conversation's and a project's are in `pictures/` in the folder
/// its sessions work in, so the companion reads them where it works; an item's are in the item's folder, so they
/// go when the item does. A course conversation keeps none.
extension Store {
  static let picturesFolder = "pictures"

  /// Keeps `bytes` as the picture `id` sent in `conversation`, and gives its name there and where it is.
  public func keepChatPicture(
    _ bytes: Data, as fileExtension: String, id: EntityID, in conversation: ConversationRef
  ) throws -> (name: String, file: URL) {
    let name = try Self.plainName("\(id).\(fileExtension)")
    let file = try picturesFolder(of: conversation).appending(path: name)
    try write(bytes, to: file)
    return (name, file)
  }

  /// Where the picture named `name` in `conversation` is.
  public func chatPicture(named name: String, in conversation: ConversationRef) throws -> URL {
    let file = try picturesFolder(of: conversation).appending(path: try Self.plainName(name))
    guard FileManager.default.fileExists(atPath: file.path(percentEncoded: false)) else {
      throw StoreError.notFound(relativePath(of: file))
    }
    return file
  }

  public func chatPictureBytes(named name: String, in conversation: ConversationRef) throws -> Data {
    try read(try chatPicture(named: name, in: conversation))
  }

  /// The bytes of a file handed to a command, such as a picture sent from another Mac.
  public func uploadedBytes(_ file: URL) throws -> Data {
    try read(file)
  }

  private func picturesFolder(of conversation: ConversationRef) throws -> URL {
    switch conversation {
    case .main, .project:
      home(conversation.home).folder.appending(path: Self.picturesFolder, directoryHint: .isDirectory)
    case .item(let item): try itemFolder(item).appending(path: Self.picturesFolder, directoryHint: .isDirectory)
    case .course(let course): throw StoreError.notFound("pictures of course \(course)")
    }
  }
}
