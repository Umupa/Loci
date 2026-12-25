import Foundation

/// How a host reaches a relay: a self-hosted one at `url`, or the built-in relay when `url` is `nil`.
public struct RelaySettings: Hashable, Codable, Sendable {
  /// `wss://` or `ws://` address of a self-hosted relay, or `nil` for the built-in relay.
  public var url: URL?
  /// Whether a registration key is saved for the self-hosted relay.
  public var hasRegistrationKey: Bool

  public init(url: URL? = nil, hasRegistrationKey: Bool = false) {
    self.url = url
    self.hasRegistrationKey = hasRegistrationKey
  }

  /// The control feed over which a Mac tells connected peers its active custom relay URL (`URL?`).
  public static let feed = "relayAddress"

  /// Normalizes a user-entered relay address (`wss://`, `ws://`, or `https://` -> `wss://`, `http://` -> `ws://`),
  /// trimming whitespace and trailing slashes. Empty input gives `nil`.
  public static func parseURL(_ text: String?) throws(HostError) -> URL? {
    guard let raw = text?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
      return nil
    }
    guard var components = URLComponents(string: raw) else {
      throw .invalidRequest("Invalid relay URL")
    }
    switch components.scheme?.lowercased() {
    case "wss", "https":
      components.scheme = "wss"
    case "ws", "http":
      components.scheme = "ws"
    default:
      throw .invalidRequest("Relay URL must start with wss:// or ws://")
    }
    guard let host = components.host, !host.isEmpty else {
      throw .invalidRequest("Relay URL is missing a host")
    }
    if let port = components.port, !(1...65_535).contains(port) {
      throw .invalidRequest("Relay URL has an invalid port")
    }
    components.query = nil
    components.fragment = nil
    while components.path.count > 1 && components.path.hasSuffix("/") {
      components.path.removeLast()
    }
    if components.path == "/" {
      components.path = ""
    }
    guard let normalized = components.url else {
      throw .invalidRequest("Invalid relay URL")
    }
    return normalized
  }
}

/// Implemented by a host that stores and applies self-hosted relay settings.
public protocol RelaySettingsHandling: Sendable {
  func relaySettings() async throws(HostError) -> RelaySettings
  func setRelaySettings(_ command: SetRelaySettings) async throws(HostError) -> RelaySettings
}

extension CommandHandler {
  public func relaySettings() async throws(HostError) -> RelaySettings {
    if let handling = self as? any RelaySettingsHandling {
      return try await handling.relaySettings()
    }
    return RelaySettings()
  }

  public func setRelaySettings(_ command: SetRelaySettings) async throws(HostError) -> RelaySettings {
    guard let handling = self as? any RelaySettingsHandling else {
      throw .olderMac
    }
    return try await handling.setRelaySettings(command)
  }
}
