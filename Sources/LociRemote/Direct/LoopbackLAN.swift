import Foundation
import LociModel

/// A local network in this process, for running Macs and phones that meet without the relay. Devices join and
/// leave it; one that leaves sees nobody and is seen by nobody, and its direct connections go silent without
/// closing, as when Wi-Fi drops. Two devices may also share a tunnel, which reaches across whether or not they are
/// on the network. Each announced Mac listens on a port of its own, a new one each time it announces. It records
/// every payload sent over a direct connection, and counts the dials to each Mac.
public actor LoopbackLAN {
  private struct Announced {
    let mac: NearbyMac
    let acceptsDirect: Bool
    let port: UInt16
    let serving: @Sendable (any WebSocket, Route) async -> Void
  }

  private struct Open {
    let id: Int
    let ends: Set<Int>
    let route: Route
  }

  private var announced: [Int: Announced] = [:]
  private var present: Set<Int> = []
  private var silent: Set<MachineID> = []
  private var watchers: [Int: [Int: AsyncStream<[Sighting]>.Continuation]] = [:]
  private var open: [Open] = []
  private var cut: Set<Int> = []
  private var dials: [MachineID: Int] = [:]
  private var tunnels: Set<Set<Int>> = []
  private var nextPort: UInt16 = 40_000
  private var nextID = 0
  /// Every payload sent over a direct connection, in order.
  public private(set) var traffic: [Data] = []
  /// Tells its addresses apart from another network's.
  nonisolated let name = String(UUID().uuidString.prefix(8))

  public init() {}

  /// A device on this network, present from the start.
  public func device() -> Member {
    nextID += 1
    present.insert(nextID)
    return Member(lan: self, place: nextID)
  }

  /// The device leaves: it sees nobody, nobody sees it, and its connections on the network carry nothing more.
  /// Its tunnels stay.
  public func leave(_ member: Member) {
    present.remove(member.place)
    let lost = { (connection: Open) in connection.ends.contains(member.place) && connection.route == .direct }
    for connection in open where lost(connection) { cut.insert(connection.id) }
    open.removeAll(where: lost)
    publish()
  }

  public func join(_ member: Member) {
    present.insert(member.place)
    publish()
  }

  /// The Mac stays announced but stops answering direct dials, as one behind a firewall.
  public func silence(_ mac: MachineID) {
    silent.insert(mac)
  }

  public func directDials(to mac: MachineID) -> Int {
    dials[mac] ?? 0
  }

  /// The two devices share a tunnel until it is cut.
  public func tunnel(_ one: Member, _ other: Member) {
    tunnels.insert([one.place, other.place])
  }

  public func cutTunnel(_ one: Member, _ other: Member) {
    tunnels.remove([one.place, other.place])
    for connection in open where connection.ends == [one.place, other.place] { cut.insert(connection.id) }
    open.removeAll { $0.ends == [one.place, other.place] }
  }

  /// Where the Mac announced by `member` listens, on this network or on its tunnels; `nil` until it announces.
  public func address(of member: Member, _ kind: DirectAddress.Kind) -> DirectAddress? {
    announced[member.place].map { member.host(kind).on(port: $0.port) }
  }

  fileprivate func announce(
    _ mac: NearbyMac, acceptsDirect: Bool, from place: Int,
    serving: @escaping @Sendable (any WebSocket, Route) async -> Void
  ) -> UInt16 {
    nextPort += 1
    announced[place] = Announced(mac: mac, acceptsDirect: acceptsDirect, port: nextPort, serving: serving)
    publish()
    return nextPort
  }

  fileprivate func withdraw(from place: Int) {
    announced[place] = nil
    publish()
  }

  fileprivate func watch(from place: Int, _ continuation: AsyncStream<[Sighting]>.Continuation) {
    nextID += 1
    let id = nextID
    watchers[place, default: [:]][id] = continuation
    continuation.yield(sightings(for: place))
    continuation.onTermination = { _ in Task { await self.unwatch(place, id) } }
  }

  private func unwatch(_ place: Int, _ id: Int) {
    watchers[place]?[id] = nil
  }

  fileprivate func dial(_ sighting: Sighting, from place: Int) async throws(SocketError) -> any WebSocket {
    dials[sighting.id, default: 0] += 1
    let (target, route) = try destination(of: sighting, from: place)
    guard let mac = announced[target], mac.acceptsDirect else { throw .failed("no route to the Mac") }
    if silent.contains(sighting.id) {
      try? await Task.sleep(for: .seconds(3600))
      throw .timedOut
    }
    nextID += 1
    let id = nextID
    let record: @Sendable (SocketMessage) async -> Void = { message in await self.record(message) }
    let carries: @Sendable () async -> Bool = { await !self.cut.contains(id) }
    let outside = LoopbackSocket(carries: carries, received: record)
    let inside = LoopbackSocket(carries: carries, received: record)
    await LoopbackSocket.connect(outside, inside)
    open.append(Open(id: id, ends: [place, target], route: route))
    Task { await mac.serving(inside, route) }
    return outside
  }

  private func destination(of sighting: Sighting, from place: Int) throws(SocketError) -> (Int, Route) {
    let onNetwork = { (target: Int) in self.present.contains(place) && self.present.contains(target) }
    switch sighting.endpoint {
    case .loopback(let target):
      guard onNetwork(target) else { throw .failed("no route to the Mac") }
      return (target, .direct)
    case .address(let address):
      let parts = address.host.split(separator: "-")
      guard parts.count == 3, parts[0] == address.kind.rawValue, parts[1] == name, let target = Int(parts[2]),
        announced[target]?.port == address.port
      else { throw .failed("nobody listens there") }
      switch address.kind {
      case .lan: guard onNetwork(target) else { throw .failed("no route to the Mac") }
      case .tunnel: guard tunnels.contains([place, target]) else { throw .failed("no route to the Mac") }
      }
      return (target, address.route)
    case .bonjour:
      throw .failed("not on this network")
    }
  }

  private func record(_ message: SocketMessage) {
    switch message {
    case .binary(let data): traffic.append(data)
    case .text(let text): traffic.append(Data(text.utf8))
    }
  }

  private func sightings(for place: Int) -> [Sighting] {
    guard present.contains(place) else { return [] }
    return announced.filter { $0.key != place && present.contains($0.key) }.sorted { $0.key < $1.key }.map {
      Sighting(mac: $0.value.mac, acceptsDirect: $0.value.acceptsDirect, endpoint: .loopback($0.key))
    }
  }

  private func publish() {
    for (place, continuations) in watchers {
      let seen = sightings(for: place)
      for continuation in continuations.values { continuation.yield(seen) }
    }
  }

  /// One device's view of the network, and the addresses it answers on there and on its tunnels.
  public struct Member: NearbyDiscovery, LocalAddresses {
    let lan: LoopbackLAN
    let place: Int

    public func watch() -> AsyncStream<[LocalAddress]> {
      AsyncStream { $0.yield([host(.lan), host(.tunnel)]) }
    }

    func host(_ kind: DirectAddress.Kind) -> LocalAddress {
      LocalAddress(host: "\(kind.rawValue)-\(lan.name)-\(place)", kind: kind)
    }

    public func advertise(
      _ mac: NearbyMac, listening: @escaping @Sendable (UInt16) async -> Void,
      serving: @escaping @Sendable (any WebSocket, Route) async -> Void
    ) async {
      await listening(await lan.announce(mac, acceptsDirect: true, from: place, serving: serving))
      await Self.untilCancelled()
      await lan.withdraw(from: place)
    }

    /// Announces the Mac as a Loci from before direct connections: listed, but never dialed.
    public func advertiseWithoutDirect(_ mac: NearbyMac) async {
      _ = await lan.announce(mac, acceptsDirect: false, from: place) { socket, _ in await socket.close(code: 1000) }
      await Self.untilCancelled()
      await lan.withdraw(from: place)
    }

    public func browse() -> AsyncStream<[Sighting]> {
      let (sightings, continuation) = AsyncStream.makeStream(of: [Sighting].self)
      Task { await lan.watch(from: place, continuation) }
      return sightings
    }

    public func dial(_ sighting: Sighting) async throws(SocketError) -> any WebSocket {
      try await lan.dial(sighting, from: place)
    }

    private static func untilCancelled() async {
      while !Task.isCancelled { try? await Task.sleep(for: .seconds(3600)) }
    }
  }
}
