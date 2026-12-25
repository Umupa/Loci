import Foundation
import LociModel
import Network

/// This Mac's IPv4 addresses on its local networks, read from its interfaces each time the network changes.
/// Tunnel interfaces (`utun`, `tailscale`, `wg`, `ipsec`, `ppp`) and CGNAT (`100.64.0.0/10`) addresses are excluded
/// so connections use sub-millisecond local networks or the relay instead of TCP-over-tunnel relays.
public struct InterfaceAddresses: LocalAddresses {
  /// An interface's name and an IPv4 address on it.
  package typealias Interface = (name: String, ipv4: String)

  private let interfaces: @Sendable () -> [Interface]
  private let changes: any NetworkChanges

  public init() {
    self.init(interfaces: Self.systemInterfaces, changes: PathChanges())
  }

  package init(
    interfaces: @escaping @Sendable () -> [Interface], changes: any NetworkChanges
  ) {
    self.interfaces = interfaces
    self.changes = changes
  }

  public func watch() -> AsyncStream<[LocalAddress]> {
    let (addresses, continuation) = AsyncStream.makeStream(of: [LocalAddress].self, bufferingPolicy: .unbounded)
    let changes = changes.changes()
    let listing = Task { [interfaces] in
      var last: [LocalAddress]?
      let initial = Self.addresses(in: interfaces())
      last = initial
      continuation.yield(initial)
      for await _ in changes {
        let listed = Self.addresses(in: interfaces())
        guard listed != last else { continue }
        last = listed
        continuation.yield(listed)
      }
      continuation.finish()
    }
    continuation.onTermination = { _ in
      listing.cancel()
    }
    return addresses
  }

  /// Private local-network addresses worth giving, each once.
  package static func addresses(in interfaces: [Interface]) -> [LocalAddress] {
    var seen: Set<String> = []
    return interfaces.compactMap { interface -> LocalAddress? in
      guard let kind = kind(of: interface), seen.insert(interface.ipv4).inserted else { return nil }
      return LocalAddress(host: interface.ipv4, kind: kind)
    }
  }

  /// Classifies an interface address: only RFC1918 private addresses on non-tunnel local interfaces qualify as `.lan`.
  /// Loopback, link-local, tunnel interfaces, and `100.64.0.0/10` CGNAT addresses are excluded.
  package static func kind(of interface: Interface) -> DirectAddress.Kind? {
    let loweredName = interface.name.lowercased()
    if tunnelPrefixes.contains(where: loweredName.hasPrefix) { return nil }
    guard let octets = ipv4Octets(of: interface.ipv4) else { return nil }
    if octets[0] == 127 || (octets[0] == 169 && octets[1] == 254) { return nil }
    if octets[0] == 100 && (64...127).contains(octets[1]) { return nil }
    let isPrivate =
      octets[0] == 10
      || (octets[0] == 172 && (16...31).contains(octets[1]))
      || (octets[0] == 192 && octets[1] == 168)
    return isPrivate ? .lan : nil
  }

  /// Whether `host` is a Tailscale MagicDNS name or a `100.64.0.0/10` CGNAT tunnel address that must not be probed as
  /// a direct route.
  public static func isTailscaleOrCGNAT(_ host: String) -> Bool {
    let lowered = host.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    let trimmed = lowered.hasSuffix(".") ? String(lowered.dropLast()) : lowered
    if trimmed.hasSuffix(".ts.net") || trimmed.hasSuffix(".tailscale.net") {
      return true
    }
    if let octets = ipv4Octets(of: trimmed), octets[0] == 100 && (64...127).contains(octets[1]) {
      return true
    }
    return false
  }

  private static let tunnelPrefixes = ["utun", "ipsec", "ppp", "wg", "tailscale", "tun", "tap", "gif", "stf"]

  private static func ipv4Octets(of text: String) -> [UInt8]? {
    guard let address = IPv4Address(text) else { return nil }
    let octets = [UInt8](address.rawValue)
    return octets.count == 4 ? octets : nil
  }

  private static func systemInterfaces() -> [Interface] {
    var first: UnsafeMutablePointer<ifaddrs>?
    guard getifaddrs(&first) == 0, let first else { return [] }
    defer { freeifaddrs(first) }
    var found: [Interface] = []
    for entry in sequence(first: first, next: { $0.pointee.ifa_next }) {
      guard let address = entry.pointee.ifa_addr, address.pointee.sa_family == UInt8(AF_INET),
        entry.pointee.ifa_flags & UInt32(IFF_UP) != 0
      else { continue }
      var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
      guard
        getnameinfo(address, socklen_t(address.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST)
          == 0
      else { continue }
      found.append(
        (
          String(cString: entry.pointee.ifa_name),
          String(decoding: host.prefix { $0 != 0 }.map(UInt8.init), as: UTF8.self)
        ))
    }
    return found
  }
}

/// How a connection that came to the direct listener reached this Mac.
enum TunnelSign {
  static func route(of path: NWPath?, from endpoint: NWEndpoint?) -> Route {
    if path?.usesInterfaceType(.other) == true { return .tunnel }
    guard case .hostPort(.ipv4(let address), _) = endpoint else { return .direct }
    let octets = [UInt8](address.rawValue)
    return octets.count == 4 && octets[0] == 100 && (64...127).contains(octets[1]) ? .tunnel : .direct
  }
}
