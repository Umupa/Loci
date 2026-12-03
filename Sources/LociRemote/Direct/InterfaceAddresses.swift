import Foundation
import LociModel
import Network

/// This Mac's IPv4 addresses on its local networks and tunnels, read from its interfaces each time the network
/// changes. A tunnel address that has a name, such as Tailscale's MagicDNS, gets it too: the addresses go out at
/// once, and again with the name when the lookup answers within its patience.
public struct InterfaceAddresses: LocalAddresses {
  /// An interface's name and an IPv4 address on it.
  package typealias Interface = (name: String, ipv4: String)

  private let interfaces: @Sendable () -> [Interface]
  private let changes: any NetworkChanges
  private let lookup: @Sendable (String) async -> String?
  private let patience: Duration
  private let clock: any Clock<Duration>

  public init() {
    self.init(
      interfaces: Self.systemInterfaces, changes: PathChanges(), lookup: Self.reverseName, patience: .seconds(2),
      clock: ContinuousClock())
  }

  package init(
    interfaces: @escaping @Sendable () -> [Interface], changes: any NetworkChanges,
    lookup: @escaping @Sendable (String) async -> String?, patience: Duration, clock: any Clock<Duration>
  ) {
    self.interfaces = interfaces
    self.changes = changes
    self.lookup = lookup
    self.patience = patience
    self.clock = clock
  }

  private enum Event: Sendable {
    case changed
    case named(String, String?)
  }

  public func watch() -> AsyncStream<[LocalAddress]> {
    let (addresses, continuation) = AsyncStream.makeStream(of: [LocalAddress].self, bufferingPolicy: .unbounded)
    let (events, input) = AsyncStream.makeStream(of: Event.self)
    let changes = changes.changes()
    let watching = Task {
      for await _ in changes { input.yield(.changed) }
    }
    let listing = Task { [interfaces, lookup, patience, clock] in
      var names: [String: String?] = [:]
      var last: [LocalAddress]?
      input.yield(.changed)
      for await event in events {
        if case .named(let ip, let name) = event { names[ip] = name }
        let found = Self.addresses(in: interfaces())
        for address in found where address.kind == .tunnel && names[address.host] == nil {
          names[address.host] = .some(nil)
          let ip = address.host
          Task {
            let name = await Self.within(patience, on: clock) { await lookup(ip) }
            input.yield(.named(ip, name))
          }
        }
        let listed = found + found.compactMap { names[$0.host] ?? nil }.map { LocalAddress(host: $0, kind: .tunnel) }
        guard listed != last else { continue }
        last = listed
        continuation.yield(listed)
      }
    }
    continuation.onTermination = { _ in
      watching.cancel()
      listing.cancel()
      input.finish()
    }
    return addresses
  }

  /// The addresses worth giving, local networks before tunnels, each once.
  package static func addresses(in interfaces: [Interface]) -> [LocalAddress] {
    var seen: Set<String> = []
    let found = interfaces.compactMap { interface -> LocalAddress? in
      guard let kind = kind(of: interface), seen.insert(interface.ipv4).inserted else { return nil }
      return LocalAddress(host: interface.ipv4, kind: kind)
    }
    return found.filter { $0.kind == .lan } + found.filter { $0.kind == .tunnel }
  }

  /// A tunnel's interface carries any address; another interface only a private one. Loopback and link-local
  /// addresses reach nobody else.
  package static func kind(of interface: Interface) -> DirectAddress.Kind? {
    guard let octets = IPv4Address(interface.ipv4).map({ [UInt8]($0.rawValue) }), octets.count == 4,
      octets[0] != 127, !(octets[0] == 169 && octets[1] == 254)
    else { return nil }
    if ["utun", "ipsec", "ppp", "wg", "tailscale"].contains(where: interface.name.hasPrefix) { return .tunnel }
    if octets[0] == 100, (64...127).contains(octets[1]) { return .tunnel }
    let isPrivate =
      octets[0] == 10 || (octets[0] == 172 && (16...31).contains(octets[1])) || (octets[0] == 192 && octets[1] == 168)
    return isPrivate ? .lan : nil
  }

  private static func within(
    _ limit: Duration, on clock: any Clock<Duration>, _ body: @escaping @Sendable () async -> String?
  )
    async -> String?
  {
    await withTaskGroup(of: String?.self) { group in
      group.addTask { await body() }
      group.addTask {
        try? await clock.sleep(for: limit)
        return nil
      }
      let first = await group.next() ?? nil
      group.cancelAll()
      return first
    }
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

  /// The name the network's resolver gives an address, such as a MagicDNS name for a Tailscale address.
  private static func reverseName(of ipv4: String) async -> String? {
    var address = sockaddr_in()
    address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
    address.sin_family = sa_family_t(AF_INET)
    guard inet_pton(AF_INET, ipv4, &address.sin_addr) == 1 else { return nil }
    var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
    let answered = withUnsafePointer(to: &address) {
      $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
        getnameinfo($0, socklen_t(MemoryLayout<sockaddr_in>.size), &host, socklen_t(host.count), nil, 0, NI_NAMEREQD)
      }
    }
    guard answered == 0 else { return nil }
    let name = String(decoding: host.prefix { $0 != 0 }.map(UInt8.init), as: UTF8.self)
    let trimmed = name.hasSuffix(".") ? String(name.dropLast()) : name
    return trimmed.contains(".") && trimmed != ipv4 ? trimmed : nil
  }
}

/// How a connection that came to the direct listener reached this Mac: through a tunnel when it arrived on a
/// tunnel's interface or from a Tailscale address, on the same network otherwise.
enum TunnelSign {
  static func route(of path: NWPath?, from endpoint: NWEndpoint?) -> Route {
    if path?.usesInterfaceType(.other) == true { return .tunnel }
    guard case .hostPort(.ipv4(let address), _) = endpoint else { return .direct }
    let octets = [UInt8](address.rawValue)
    return octets.count == 4 && octets[0] == 100 && (64...127).contains(octets[1]) ? .tunnel : .direct
  }
}
