import Foundation

/// A picture the person sent with a message: where it is on disk, for agents that read it from there, and its
/// bytes, for agents that take it inline.
public struct AgentPicture: Hashable, Sendable {
  public let file: URL
  /// `image/jpeg`, `image/png`, `image/gif` or `image/webp`.
  public let mediaType: String
  public let bytes: Data

  public init(file: URL, mediaType: String, bytes: Data) {
    self.file = file
    self.mediaType = mediaType
    self.bytes = bytes
  }

  var base64: String { bytes.base64EncodedString() }
}
