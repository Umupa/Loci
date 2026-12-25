/// What one end of a connection understands, exchanged when the connection is made, so a newer end can
/// tell what an older one does not know before asking it.
public struct WireCapabilities: Hashable, Codable, Sendable {
  /// Rises only when the frames or the handshake change in a way an older end cannot read.
  public let protocolVersion: Int
  public let commands: Set<String>
  public let subscriptions: Set<String>

  public init(protocolVersion: Int, commands: Set<String>, subscriptions: Set<String>) {
    self.protocolVersion = protocolVersion
    self.commands = commands
    self.subscriptions = subscriptions
  }

  public func knows(command name: String) -> Bool {
    commands.contains(name)
  }

  public func knows(subscription name: String) -> Bool {
    subscriptions.contains(name)
  }
}

extension Wire {
  public static let protocolVersion = 1

  /// What this Loci answers when it is opened.
  public static let capabilities = WireCapabilities(
    protocolVersion: protocolVersion, commands: Set(commands.map(\.name)),
    subscriptions: Set(subscriptions.map { $0.name }).union([DirectAddress.feed, RelaySettings.feed]))
}
