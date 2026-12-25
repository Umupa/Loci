import Foundation
import LociModel
import LociRemote
import os

/// Who a device is to the Macs it opens.
public enum Identity: Sendable {
  case mac(Machine)
  case phone(Phone)
}

/// The Macs this device is paired with, opened directly on the same network and through the relay otherwise: a
/// connection to each is kept up so the roster shows who is reachable and how, and what was seen of each is kept
/// for reading while it is offline. Both a Mac and an iPhone pair and open Macs with this.
public actor PairedMacs: PairedMachines {
  public nonisolated let identity: Identity
  nonisolated let folder: MachineFolder
  let key: DeviceKey
  var access: RelayAccess
  let direct: DirectAccess
  let now: @Sendable () -> Timestamp
  var peers: [PairedPeer]
  var clientCustomRelay: URL?
  /// The Mac this device shows, as chosen last; see `ShownMacs`.
  var chosen: MachineID?
  var links: [MachineID: PeerLink] = [:]
  private var linkStates: [MachineID: Link] = [:]
  private var watchers: [Int: AsyncStream<[PairedMachine]>.Continuation] = [:]
  private var nextWatcher = 0
  private var forgot: @Sendable (MachineID) async -> Void = { _ in }
  private var isStarted = false
  /// The Macs on the local network as last seen, paired or not.
  var sightings: [Sighting] = []
  /// Whether the local network has been looked at once since starting.
  var hasLooked = false
  var lookWaiter: CheckedContinuation<Void, Never>?
  private var watching: [Task<Void, Never>] = []

  static let log = Logger(subsystem: "com.loci.native.dev", category: "paired-macs")

  /// `direct` finds Macs on the same network and dials them; without it every Mac is reached through the relay.
  public init(
    as identity: Identity, key: DeviceKey, access: RelayAccess, direct: DirectAccess = .none, folder: MachineFolder,
    now: @escaping @Sendable () -> Timestamp
  ) {
    self.identity = identity
    self.key = key
    self.access = access
    self.direct = direct
    self.folder = folder
    self.now = now
    peers = folder.roster()
    chosen = folder.chosenMac()
    clientCustomRelay = folder.clientRelayURL()
  }

  /// Connects to every paired Mac and watches the local network, once however often it is called. `forgot` runs
  /// after a Mac has left the roster and its connections closed.
  public func start(forgot: @escaping @Sendable (MachineID) async -> Void = { _ in }) async {
    guard !isStarted else { return }
    isStarted = true
    self.forgot = forgot
    let found = direct.discovery.browse()
    let changes = direct.changes.changes()
    watching = [
      Task { [weak self] in
        for await sightings in found { await self?.saw(sightings) }
      },
      Task { [weak self] in
        for await _ in changes { await self?.resume() }
      },
    ]
    await firstLook()
    for peer in peers { await connect(peer) }
  }

  /// Checks existing connections and retries disconnected Macs when the app comes to the foreground.
  public func resume() async {
    await withTaskGroup(of: Void.self) { group in
      for link in links.values { group.addTask { await link.resume() } }
    }
  }

  /// Closes every connection and stops watching the local network.
  public func stop() async {
    for task in watching { task.cancel() }
    watching = []
    for link in links.values { await link.stop() }
    links = [:]
  }

  public nonisolated func macs() -> AsyncStream<[PairedMachine]> {
    let (macs, continuation) = AsyncStream.makeStream(
      of: [PairedMachine].self, bufferingPolicy: .bufferingNewest(1))
    Task { await self.watch(continuation) }
    return macs
  }

  public nonisolated func open(_ machine: MachineID) -> any LociModel.Host {
    RemoteHost(
      machine: machine, folder: folder, link: { [weak self] in await self?.links[machine] },
      keep: { [weak self] body, name, request in await self?.keep(body, as: name, request: request, on: machine) })
  }

  public func remove(_ machine: MachineID) async {
    await forget(machine, telling: true)
  }

  public var isEmpty: Bool { peers.isEmpty }

  package func link(to machine: MachineID) -> PeerLink? {
    links[machine]
  }

  package func isPaired(_ machine: MachineID, key: Data) -> Bool {
    peers.contains { $0.machine.id == machine && $0.address.publicKey == key }
  }

  /// Adds a Mac that was just paired and shows it, or updates its name, address and relay if it was already there.
  package func add(_ machine: Machine, at address: PeerAddress, relayURL: URL? = nil) async {
    var peer = PairedPeer(machine: machine, address: address, pairedAt: now(), relayURL: relayURL)
    if let index = peers.firstIndex(where: { $0.machine.id == machine.id }) {
      peer.reach = peers[index].reach
      peer.addresses = peers[index].addresses
      if peer.relayURL == nil {
        peer.relayURL = peers[index].relayURL
      }
      peers[index] = peer
      await links.removeValue(forKey: machine.id)?.stop()
    } else {
      peers.append(peer)
      keepChosen(machine.id)
    }
    save()
    await connect(peer)
    publishRoster()
  }

  /// Removes a Mac: its connections close at once, and it is told when `telling`.
  package func forget(_ machine: MachineID, telling: Bool) async {
    guard let index = peers.firstIndex(where: { $0.machine.id == machine }) else { return }
    peers.remove(at: index)
    save()
    if chosen == machine { keepChosen(peers.first?.machine.id) }
    let link = links.removeValue(forKey: machine)
    linkStates[machine] = nil
    try? folder.forget(machine)
    publishRoster()
    if telling { await link?.sayUnpaired() }
    await link?.stop()
    await forgot(machine)
  }

  /// Keeps what was seen of a Mac for reading while it is offline, unless it has left the roster.
  package func keep(_ body: Data, as name: String, request: Data, on machine: MachineID) {
    guard peers.contains(where: { $0.machine.id == machine }) else { return }
    try? folder.cache(body, as: name, request: request, on: machine)
  }

  private func watch(_ continuation: AsyncStream<[PairedMachine]>.Continuation) {
    nextWatcher += 1
    let id = nextWatcher
    watchers[id] = continuation
    continuation.yield(current)
    continuation.onTermination = { _ in Task { await self.dropWatcher(id) } }
  }

  private func dropWatcher(_ id: Int) {
    watchers[id] = nil
  }

  private var current: [PairedMachine] {
    peers.map {
      PairedMachine(machine: $0.machine, link: linkStates[$0.machine.id] ?? .reconnecting, reach: $0.reach)
    }
  }

  func publishRoster() {
    let macs = current
    for watcher in watchers.values { watcher.yield(macs) }
  }

  func connect(_ peer: PairedPeer) async {
    let id = peer.machine.id
    let link = PeerLink(
      peer: peer, identity: identity, key: key, access: access, direct: direct,
      sighting: sighting(of: peer.address), clientRelayURL: clientCustomRelay
    ) { [weak self] event in
      await self?.handle(event, from: id)
    }
    links[id] = link
    await link.start()
  }

  private func handle(_ event: PeerEvent, from machine: MachineID) async {
    switch event {
    case .link(let link):
      guard links[machine] != nil else { return }
      linkStates[machine] = link
      publishRoster()
    case .refused, .unpaired:
      await forget(machine, telling: false)
    case .addresses(let addresses):
      guard let index = peers.firstIndex(where: { $0.machine.id == machine }) else { return }
      peers[index].addresses = addresses
      save()
    case .relayURL(let url):
      guard let index = peers.firstIndex(where: { $0.machine.id == machine }) else { return }
      peers[index].relayURL = url
      save()
    }
  }

  func save() {
    do {
      try folder.saveRoster(peers)
    } catch {
      Self.log.error("could not save the roster: \(error.localizedDescription, privacy: .public)")
    }
  }
}
