import Foundation
import LociModel

/// A local network in this process, for running Macs and phones that meet without the relay. Devices join and
/// leave it; one that leaves sees nobody and is seen by nobody, and its direct connections go silent without
/// closing, as when Wi-Fi drops. It records every payload sent over a direct connection, and counts the dials to
/// each Mac.
public actor LoopbackLAN {
  private struct Announced {
    let mac: NearbyMac
    let acceptsDirect: Bool
    let serving: @Sendable (any WebSocket) async -> Void
  }

  private struct Open {
    let id: Int
    let ends: Set<Int>
  }

  private var announced: [Int: Announced] = [:]
  private var present: Set<Int> = []
  private var silent: Set<MachineID> = []
  private var watchers: [Int: [Int: AsyncStream<[Sighting]>.Continuation]] = [:]
  private var open: [Open] = []
  private var cut: Set<Int> = []
  private var dials: [MachineID: Int] = [:]
  private var nextID = 0
  /// Every payload sent over a direct connection, in order.
  public private(set) var traffic: [Data] = []

  public init() {}

  /// A device on this network, present from the start.
  public func device() -> Member {
    nextID += 1
    present.insert(nextID)
    return Member(lan: self, place: nextID)
  }

  /// The device leaves: it sees nobody, nobody sees it, and its direct connections carry nothing more.
  public func leave(_ member: Member) {
    present.remove(member.place)
    for connection in open where connection.ends.contains(member.place) { cut.insert(connection.id) }
    open.removeAll { $0.ends.contains(member.place) }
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

  fileprivate func announce(
    _ mac: NearbyMac, acceptsDirect: Bool, from place: Int,
    serving: @escaping @Sendable (any WebSocket) async -> Void
  ) {
    announced[place] = Announced(mac: mac, acceptsDirect: acceptsDirect, serving: serving)
    publish()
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
    guard case .loopback(let target) = sighting.endpoint else { throw .failed("not on this network") }
    dials[sighting.id, default: 0] += 1
    guard present.contains(place), present.contains(target), let mac = announced[target], mac.acceptsDirect else {
      throw .failed("no route to the Mac")
    }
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
    open.append(Open(id: id, ends: [place, target]))
    Task { await mac.serving(inside) }
    return outside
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

  /// One device's view of the network.
  public struct Member: NearbyDiscovery {
    let lan: LoopbackLAN
    let place: Int

    public func advertise(_ mac: NearbyMac, serving: @escaping @Sendable (any WebSocket) async -> Void) async {
      await lan.announce(mac, acceptsDirect: true, from: place, serving: serving)
      await Self.untilCancelled()
      await lan.withdraw(from: place)
    }

    /// Announces the Mac as a Loci from before direct connections: listed, but never dialed.
    public func advertiseWithoutDirect(_ mac: NearbyMac) async {
      await lan.announce(mac, acceptsDirect: false, from: place) { await $0.close(code: 1000) }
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
