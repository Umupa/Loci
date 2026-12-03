/// Where a Mac can be dialed straight, as it tells the devices that open it over a connection already
/// authenticated. Whoever dials it still checks the Mac's key in the handshake, so the address needs no trust.
public struct DirectAddress: Hashable, Codable, Sendable {
  /// An IP address or a name such as a MagicDNS one.
  public let host: String
  public let port: UInt16
  public let kind: Kind

  public enum Kind: String, Hashable, Codable, Sendable {
    /// On a local network the Mac is on.
    case lan
    /// On a tunnel the Mac is on, such as Tailscale or a VPN.
    case tunnel
  }

  public init(host: String, port: UInt16, kind: Kind) {
    self.host = host
    self.port = port
    self.kind = kind
  }

  /// The way a connection to this address goes.
  public var route: Route {
    switch kind {
    case .lan: .direct
    case .tunnel: .tunnel
    }
  }

  /// The port a Mac listens on for direct connections when it is free, so an address kept from before still
  /// reaches it after it restarts.
  public static let preferredPort: UInt16 = 47_613

  /// The name of the feed of a Mac's direct addresses. Its connection answers it, not its host.
  public static let feed = "directAddresses"
}
