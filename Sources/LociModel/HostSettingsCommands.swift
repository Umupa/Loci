import Foundation

/// Where the host keeps its files, to show. Revealing the folder goes through `Host.localFile`.
public struct DataLocation: RemoteCommand {
  public static let name = "settings.dataLocation"

  public init() {}

  public func run(on handler: any CommandHandler) async throws(HostError) -> HostPath {
    await handler.dataLocation()
  }
}

/// Reads this host's custom self-hosted relay configuration.
public struct ReadRelaySettings: RemoteCommand {
  public static let name = "settings.relay"

  public init() {}

  public func run(on handler: any CommandHandler) async throws(HostError) -> RelaySettings {
    try await handler.relaySettings()
  }
}

/// Updates this host's custom self-hosted relay URL and optional registration key, reconnecting live relay sessions.
public struct SetRelaySettings: RemoteCommand {
  public static let name = "settings.setRelay"

  /// How the saved registration key should change.
  public enum KeyChange: Hashable, Codable, Sendable {
    /// Keep the currently saved registration key unchanged.
    case keep
    /// Replace the registration key; `nil` or empty removes it.
    case set(String?)
  }

  /// Custom relay URL (`wss://...` or `ws://...`), or `nil` / empty string to use the built-in relay.
  public let url: String?
  public let registrationKey: KeyChange

  public init(url: String?, registrationKey: KeyChange = .keep) {
    self.url = url
    self.registrationKey = registrationKey
  }

  public func run(on handler: any CommandHandler) async throws(HostError) -> RelaySettings {
    try await handler.setRelaySettings(self)
  }
}
