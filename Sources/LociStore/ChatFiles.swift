import Foundation
import LociModel

/// `chat.jsonl` in an item's folder: the chat about the item, one message a line, only ever appended to until it is
/// cleared. It goes with the item when the item is deleted.
extension Store {
  static let chatFile = "chat.jsonl"

  /// The messages in the order they were said. Lines that cannot be read are skipped.
  public func chat(of item: EntityID) throws -> [ChatMessage] {
    guard let file = existing(try itemFolder(item).appending(path: Self.chatFile)) else { return [] }
    return try readText(file).split(separator: "\n").compactMap { line in
      try? JSONDecoder().decode(ChatMessage.self, from: Data(line.utf8))
    }
  }

  public func append(_ message: ChatMessage, toChatOf item: EntityID) throws {
    try appendLine(try Formats.line(message), to: try itemFolder(item).appending(path: Self.chatFile))
  }

  public func removeChat(of item: EntityID) throws {
    guard let file = existing(try itemFolder(item).appending(path: Self.chatFile)) else { return }
    try FileManager.default.removeItem(at: file)
  }
}
