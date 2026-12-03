import Foundation

/// A picture the person sent in a conversation, kept beside it as the upload it came in: its file there, and its
/// size, so a message can be laid out before the picture arrives.
public struct ChatPicture: Hashable, Codable, Sendable, Identifiable {
  /// The upload's, which the sender knows before the message is sent.
  public let id: EntityID
  /// `jpg`, `png`, `gif` or `webp`.
  public let fileExtension: String
  public let width: Int
  public let height: Int

  public init(id: EntityID, fileExtension: String, width: Int, height: Int) {
    self.id = id
    self.fileExtension = fileExtension
    self.width = width
    self.height = height
  }

  /// Its file's name beside the conversation.
  public var name: String { "\(id).\(fileExtension)" }

  /// The most pictures one message carries.
  public static let mostInAMessage = 6
  /// The longest side a picture keeps; a larger one is scaled down before it is sent.
  public static let longestSide = 2048
}

/// The bytes of a picture sent in a conversation, by its name there.
public struct ReadChatPicture: RemoteCommand {
  public static let name = "conversation.picture"
  public let conversation: ConversationRef
  public let picture: String

  public init(in conversation: ConversationRef, named picture: String) {
    self.conversation = conversation
    self.picture = picture
  }

  public func run(on handler: any CommandHandler) async throws(HostError) -> Data {
    try await handler.chatPicture(self)
  }
}
