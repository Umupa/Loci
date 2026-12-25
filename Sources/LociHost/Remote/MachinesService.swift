import Foundation
import LociClient
import LociModel
import LociRemote
import LociStore
import os

/// The Macs this one is paired with, served and opened directly on the same network or through the relay, and
/// the phones that open it. Opening Macs and pairing with a nearby one is `PairedMacs`; this Mac also registers
/// with the relay and listens on the local network so paired Macs and phones can open it, and answers pairing
/// requests and invites. Phones are only served: this Mac never dials one.
public actor MachinesService: Machines {
  public nonisolated let this: Machine
  nonisolated let availabilityBox: RelayAvailabilityBox
  public nonisolated var availability: RemoteAvailability { availabilityBox.current }
  nonisolated let local: any LociModel.Host
  nonisolated let paired: PairedMacs
  nonisolated let uploads: UploadFolder
  nonisolated let phoneList: PairedPhones
  let defaultRelay: Relay?
  let relayCoordinator: RelayCoordinator
  var relayWatchToken: Int?
  var customRelayURL: URL?
  var customRelayKey: String?
  /// This Mac's active registration with the relay, when a built-in or self-hosted relay is configured.
  var agent: RelayAgent?
  var agentTask: Task<Void, Never>?
  var isRunning = false
  let key: DeviceKey
  let access: RelayAccess
  let discovery: any NearbyDiscovery
  let localAddresses: any LocalAddresses
  /// Where this Mac takes direct connections, once it does.
  var listeningPort: UInt16?
  /// The addresses this Mac answers on, as `localAddresses` last told them.
  var answersOn: [LocalAddress] = []
  var addressWatchers: [Int: AsyncStream<[DirectAddress]>.Continuation] = [:]
  var relayAddressWatchers: [Int: AsyncStream<[String]>.Continuation] = [:]
  let sleepGuard: any SleepGuard
  let now: @Sendable () -> Timestamp
  let newID: @Sendable () -> EntityID
  let makeSecret: @Sendable () -> Data
  /// What this Mac tells whoever opens it that it understands.
  let capabilities: WireCapabilities?
  private(set) var gateway: Gateway?
  var phones: [PairedPhone]
  /// The paired Macs as `paired` last reported them.
  private var macs: [PairedMachine]
  /// The way each phone connected now is connected; a phone with no connection is not here.
  private var phoneRoutes: [PhoneID: Route] = [:]
  private var rosterWatchers: [Int: AsyncStream<Roster>.Continuation] = [:]
  private var nextWatcher = 0
  var pending: [EntityID: PendingRequest] = [:]
  var requestWatchers: [Int: AsyncStream<[PairingRequest]>.Continuation] = [:]
  var invites = IssuedInvites()
  /// Invites whose handshake is done, waiting for the other Mac to confirm.
  var redeemed: [EntityID: IssuedInvites.Issued] = [:]
  /// The keys of the Macs whose pairing requests are being shown now.
  var asking: Set<Data> = []
  /// Whether the relay has taken this Mac's registration and not lost it since.
  var onRelay = false
  private var relayWaiters: [Int: CheckedContinuation<Bool, Never>] = [:]
  private var nextRelayWaiter = 0
  /// When each Mac's last pairing request was declined.
  var declined: [Data: Timestamp] = [:]
  private var running: [Task<Void, Never>] = []

  static let log = Logger(subsystem: "com.loci.native.dev", category: "machines")
  /// How long an invite waits for the relay to take this Mac, which it does a moment after starting.
  static let relayPatience = Duration.seconds(15)

  /// `folder` holds the roster, what was seen of each Mac, and the files arriving from them. `capabilities`
  /// is what this Mac says it understands; a test gives less to stand in for an older Loci.
  public init(
    this: Machine, key: DeviceKey, local: any LociModel.Host, access: RelayAccess, folder: MachineFolder,
    phones: PairedPhones, discovery: any NearbyDiscovery, changes: any NetworkChanges = UnchangingNetwork(),
    addresses: any LocalAddresses = NoLocalAddresses(), sleepGuard: any SleepGuard,
    now: @escaping @Sendable () -> Timestamp,
    newID: @escaping @Sendable () -> EntityID,
    makeSecret: @escaping @Sendable () -> Data = { Data((0..<32).map { _ in UInt8.random(in: 0...255) }) },
    capabilities: WireCapabilities? = Wire.capabilities,
    relayCoordinator: RelayCoordinator? = nil
  ) {
    self.capabilities = capabilities
    self.this = this
    let builtIn = access.hasDefaultRelay ? access.relay : nil
    self.defaultRelay = builtIn
    let coordinator: RelayCoordinator
    if let relayCoordinator {
      coordinator = relayCoordinator
    } else if let localHost = local as? LocalHost {
      coordinator = localHost.relayCoordinator
    } else {
      coordinator = RelayCoordinator(store: RelayConfigStore(root: folder.root))
    }
    self.relayCoordinator = coordinator
    let initialCustom = coordinator.initialConfig
    self.customRelayURL = initialCustom.url
    self.customRelayKey = initialCustom.url == nil ? nil : initialCustom.registrationKey
    let startupRelay: Relay?
    if let url = initialCustom.url {
      startupRelay = Relay(address: url, registrationKey: initialCustom.registrationKey)
    } else {
      startupRelay = builtIn
    }
    self.availabilityBox = RelayAvailabilityBox(startupRelay != nil ? .available : .missingRelay)
    self.agent = startupRelay.map {
      RelayAgent(
        relay: $0, token: key.routeToken, dialer: access.dialer, heartbeat: access.heartbeat,
        backoff: access.backoff, clock: access.clock, random: access.random)
    }
    self.key = key
    self.local = local
    self.access = access
    var clientAccess = access
    if let startupRelay {
      clientAccess.relay = Relay(address: startupRelay.address, registrationKey: nil)
      clientAccess.hasDefaultRelay = true
    } else {
      clientAccess.hasDefaultRelay = false
    }
    paired = PairedMacs(
      as: .mac(this), key: key, access: clientAccess, direct: DirectAccess(discovery: discovery, changes: changes),
      folder: folder, now: now)
    uploads = UploadFolder(root: folder.root)
    phoneList = phones
    self.discovery = discovery
    localAddresses = addresses
    self.sleepGuard = sleepGuard
    self.now = now
    self.newID = newID
    self.makeSecret = makeSecret
    self.phones = phones.load()
    macs = folder.roster().map { PairedMachine(machine: $0.machine, link: .reconnecting) }
  }

  /// Registers with the relay, connects to every paired Mac, and listens on the local network.
  public func start() async {
    isRunning = true
    try? uploads.clearUploads()
    let (watchID, initialRelay) = await relayCoordinator.watch { [weak self] config in
      await self?.applyRelayConfig(config)
    }
    relayWatchToken = watchID
    if initialRelay.url != customRelayURL || initialRelay.registrationKey != customRelayKey {
      await applyRelayConfig(initialRelay)
    } else {
      syncAvailability()
    }
    let paired = paired
    let addresses: @Sendable () -> AsyncStream<[DirectAddress]> = { [weak self] in
      self?.directAddresses() ?? AsyncStream { $0.finish() }
    }
    let relayAddresses: @Sendable () -> AsyncStream<[String]> = { [weak self] in
      self?.activeRelayAddresses() ?? AsyncStream { $0.finish() }
    }
    let gateway = Gateway(
      host: local, uploads: uploads, newID: newID, addresses: addresses, relayAddresses: relayAddresses
    ) { [weak self] caller in
      switch caller {
      case .mac(let machine): await paired.forget(machine, telling: false)
      case .phone(let phone): await self?.forget(phone)
      }
    }
    self.gateway = gateway
    let routes = await gateway.phoneRoutes()
    running.append(
      Task { [weak self] in
        for await routes in routes { await self?.show(routes) }
      })
    let pairedMacs = paired.macs()
    running.append(
      Task { [weak self] in
        for await macs in pairedMacs { await self?.show(macs) }
      })
    await paired.start { [weak self] machine in await self?.forgot(machine) }
    await sleepGuard.keepAwake(await isServing)
    startAgentLoop()
    let nearby = NearbyMac(name: this.name, model: this.model, address: key.address)
    let discovery = discovery
    let heartbeat = access.heartbeat
    let clock = access.clock
    let answersOn = localAddresses.watch()
    running.append(
      Task { [weak self] in
        for await addresses in answersOn { await self?.answer(on: addresses) }
      })
    running.append(
      Task { [weak self] in
        await discovery.advertise(nearby) { [weak self] port in
          await self?.listen(on: port)
        } serving: { [weak self] socket, route in
          await self?.answer(await heartbeat.keep(socket, on: clock), via: route)
        }
      })
  }

  /// Stops serving and closes every connection.
  public func stop() async {
    isRunning = false
    if let token = relayWatchToken {
      await relayCoordinator.unwatch(token)
      relayWatchToken = nil
    }
    agentTask?.cancel()
    agentTask = nil
    for task in running { task.cancel() }
    running = []
    for watcher in addressWatchers.values { watcher.finish() }
    addressWatchers = [:]
    for watcher in relayAddressWatchers.values { watcher.finish() }
    relayAddressWatchers = [:]
    relayChanged(on: false)
    await paired.stop()
  }

  public nonisolated func roster() -> AsyncStream<Roster> {
    let (roster, continuation) = AsyncStream.makeStream(of: Roster.self, bufferingPolicy: .bufferingNewest(1))
    Task { await self.watchRoster(continuation) }
    return roster
  }

  public nonisolated func open(_ machine: MachineID) -> any LociModel.Host {
    machine == this.id ? local : paired.open(machine)
  }

  public func remove(_ machine: MachineID) async {
    await paired.remove(machine)
  }

  public func accept(_ invite: Invite) async throws(PairingFailure) -> Machine {
    let machine = try await paired.accept(invite)
    await sleepGuard.keepAwake(true)
    return machine
  }

  /// Something is paired that may open this Mac, so it stays awake for it.
  var isServing: Bool {
    get async { await !paired.isEmpty || !phones.isEmpty }
  }

  func isPaired(_ caller: Caller) async -> Bool {
    switch caller {
    case .mac(let machine, let address): await paired.isPaired(machine.id, key: address.publicKey)
    case .phone(let phone, let key): phones.contains { $0.phone.id == phone.id && $0.publicKey == key }
    }
  }

  func allocateWatcher() -> Int {
    nextWatcher += 1
    return nextWatcher
  }

  /// Adds a Mac that was just paired, or updates its name and address if it was already there.
  func add(_ machine: Machine, at address: PeerAddress, relayURL: URL? = nil) async {
    await paired.add(machine, at: address, relayURL: relayURL)
    await sleepGuard.keepAwake(true)
  }

  func publishRoster() {
    let roster = currentRoster
    for watcher in rosterWatchers.values { watcher.yield(roster) }
  }

  private var currentRoster: Roster {
    Roster(
      this: this, paired: macs, phones: phones.map { RosterPhone(phone: $0.phone, route: phoneRoutes[$0.phone.id]) })
  }

  private func show(_ macs: [PairedMachine]) {
    self.macs = macs
    publishRoster()
  }

  private func show(_ routes: [PhoneID: Route]) {
    guard routes != phoneRoutes else { return }
    phoneRoutes = routes
    publishRoster()
  }

  private func watchRoster(_ continuation: AsyncStream<Roster>.Continuation) {
    let id = allocateWatcher()
    rosterWatchers[id] = continuation
    continuation.yield(currentRoster)
    continuation.onTermination = { _ in Task { await self.dropRosterWatcher(id) } }
  }

  private func dropRosterWatcher(_ id: Int) {
    rosterWatchers[id] = nil
  }

  private func forgot(_ machine: MachineID) async {
    await gateway?.disconnect(.mac(machine))
    await sleepGuard.keepAwake(await isServing)
  }

  func handle(_ event: AgentEvent) async {
    switch event {
    case .registered(let proto):
      Self.log.notice("registered with the relay, protocol \(proto, privacy: .public)")
      relayChanged(on: true)
    case .connection(let socket):
      Task { await self.answer(socket, via: .relay) }
    case .disconnected(let reason):
      Self.log.notice("lost the relay: \(String(describing: reason), privacy: .public)")
      relayChanged(on: false)
    case .stopped(let reason):
      Self.log.error("stopped serving through the relay: \(String(describing: reason), privacy: .public)")
      relayChanged(on: false)
    }
  }

  /// Whether the relay has this Mac now, or takes it within `patience`, as told by the access's clock.
  func isOnRelay(within patience: Duration) async -> Bool {
    if onRelay { return true }
    nextRelayWaiter += 1
    let id = nextRelayWaiter
    let clock = access.clock
    let timer = Task { [weak self] in
      try? await clock.sleep(for: patience)
      await self?.stopWaiting(id)
    }
    defer { timer.cancel() }
    return await withCheckedContinuation { relayWaiters[id] = $0 }
  }

  private func stopWaiting(_ id: Int) {
    relayWaiters.removeValue(forKey: id)?.resume(returning: onRelay)
  }

  func relayChanged(on: Bool) {
    onRelay = on
    guard on else { return }
    for waiter in relayWaiters.values { waiter.resume(returning: true) }
    relayWaiters = [:]
  }
}
