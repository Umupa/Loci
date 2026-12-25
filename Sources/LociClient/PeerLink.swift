import Foundation
import LociModel
import LociRemote

/// Reaching the relay: where it is, how to dial it, and how patient to be.
public struct RelayAccess: Sendable {
  public var relay: Relay
  public var hasDefaultRelay: Bool
  package let dialer: any SocketDialer
  package let heartbeat: Heartbeat
  package let backoff: Backoff
  package let clock: any Clock<Duration>
  package let random: @Sendable () -> Double
  /// How long the data connection stays open with no request started and none in flight.
  let dataIdle: Duration
  /// Whether to pre-open the data connection as soon as the control connection comes up.
  public let prewarmData: Bool

  private static let placeholderAddress = URL(string: "wss://unconfigured.invalid") ?? URL(filePath: "/")

  public init(
    relay: Relay, dialer: any SocketDialer, heartbeat: Heartbeat = Heartbeat(), backoff: Backoff = Backoff(),
    clock: any Clock<Duration> = ContinuousClock(), random: @escaping @Sendable () -> Double = { .random(in: 0..<1) },
    dataIdle: Duration = .seconds(60), prewarmData: Bool = false
  ) {
    self.dataIdle = dataIdle
    self.prewarmData = prewarmData
    self.relay = relay
    self.hasDefaultRelay = true
    self.dialer = dialer
    self.heartbeat = heartbeat
    self.backoff = backoff
    self.clock = clock
    self.random = random
  }

  public init(
    optionalRelay: Relay?, dialer: any SocketDialer, heartbeat: Heartbeat = Heartbeat(), backoff: Backoff = Backoff(),
    clock: any Clock<Duration> = ContinuousClock(), random: @escaping @Sendable () -> Double = { .random(in: 0..<1) },
    dataIdle: Duration = .seconds(60), prewarmData: Bool = false
  ) {
    self.dataIdle = dataIdle
    self.prewarmData = prewarmData
    self.relay = optionalRelay ?? Relay(address: Self.placeholderAddress, registrationKey: nil)
    self.hasDefaultRelay = optionalRelay != nil
    self.dialer = dialer
    self.heartbeat = heartbeat
    self.backoff = backoff
    self.clock = clock
    self.random = random
  }

  package func effectiveRelay(override relayURL: URL? = nil) -> Relay? {
    if let relayURL {
      return Relay(address: relayURL, registrationKey: nil)
    }
    return hasDefaultRelay ? relay : nil
  }

  package func open(_ address: PeerAddress, lane: Lane? = nil, relayURL: URL? = nil) async throws(SocketError)
    -> any WebSocket
  {
    guard let target = effectiveRelay(override: relayURL) else { throw .notOnRelay }
    return try await RelayClient.open(
      target, token: address.routeToken, lane: lane, dialer: dialer, heartbeat: heartbeat, clock: clock)
  }

  func pause(attempt: Int) async {
    try? await clock.sleep(for: backoff.delay(attempt: attempt, random: random()))
  }
}

/// Reaching Macs on the same network: finding them, dialing them, and noticing when the network changes.
public struct DirectAccess: Sendable {
  package let discovery: any NearbyDiscovery
  package let changes: any NetworkChanges
  /// How long a direct dial, handshake included, may take before it is given up.
  package let patience: Duration
  /// How long a connection may take to answer a ping after the network changed before it is dialed again.
  package let probe: Duration

  public init(
    discovery: any NearbyDiscovery, changes: any NetworkChanges, patience: Duration = .milliseconds(1500),
    probe: Duration = .seconds(3)
  ) {
    self.discovery = discovery
    self.changes = changes
    self.patience = patience
    self.probe = probe
  }

  /// No local network: every Mac is reached through the relay, and none is found nearby or at its addresses.
  public static let none = DirectAccess(discovery: NoNetworkNearby(), changes: UnchangingNetwork())
}

/// What a link reports about its Mac.
enum PeerEvent: Sendable {
  case link(Link)
  /// The Mac answered that this one is not in its roster.
  case refused
  /// The Mac said it removed this one.
  case unpaired
  /// The Mac gave new addresses to dial it at.
  case addresses([DirectAddress])
  /// The Mac advertised a new self-hosted relay URL (`nil` when it reverted to the default relay).
  case relayURL(URL?)
}

/// The connections to one paired Mac. The control connection is kept up for as long as the Mac is in the
/// roster, dialed again after each loss: straight to the Mac on the local network (racing in parallel with the
/// relay so stale addresses never stall startup), or through the Mac's self-hosted or default relay.
package actor PeerLink {
  struct Connection: Sendable {
    let session: CallerSession
    let socket: any WebSocket
    /// Where it was dialed straight; `nil` through the relay.
    let way: Sighting?

    var route: Route { way?.route ?? .relay }
  }

  enum Retry {
    case backoff
    case waiting(Task<Void, Never>)
    case immediate
  }

  enum Dialed: Sendable {
    case connected(Connection)
    case refused
    case away
    case failed
  }

  let peer: PairedPeer
  let identity: Identity
  let key: DeviceKey
  var access: RelayAccess
  let direct: DirectAccess
  let report: @Sendable (PeerEvent) async -> Void
  nonisolated let hub = RemoteHub()
  private(set) var link = Link.reconnecting
  var reach: Reach
  var peerRelayURL: URL?
  var clientRelayURL: URL?
  /// The Mac as last seen on the local network; `nil` while it is not there.
  var sighting: Sighting?
  /// Where the Mac last said it can be dialed straight, kept in the roster.
  var addresses: [DirectAddress]
  var hearing: Task<Void, Never>?
  var hearingRelay: Task<Void, Never>?
  var control: Connection?
  var data: CallerSession?
  var dialingData: Task<CallerSession?, Never>?
  var idleTimer: Task<Void, Never>?
  var upgrading: Task<Void, Never>?
  var waysGeneration = 0
  var waiting: [Int: CheckedContinuation<CallerSession?, Never>] = [:]
  var nextWaiter = 0
  var running: Task<Void, Never>?
  var retry = Retry.backoff
  var awayWaiter: CheckedContinuation<Void, Never>?
  var isDialingControl = false
  var resumeAfterDial = false
  var isStopped = false

  init(
    peer: PairedPeer, identity: Identity, key: DeviceKey, access: RelayAccess, direct: DirectAccess,
    sighting: Sighting?, clientRelayURL: URL? = nil, report: @escaping @Sendable (PeerEvent) async -> Void
  ) {
    self.peer = peer
    self.identity = identity
    self.key = key
    self.access = access
    self.direct = direct
    self.sighting = sighting
    self.peerRelayURL = peer.relayURL
    self.clientRelayURL = clientRelayURL
    addresses = peer.addresses
    reach = peer.reach
    self.report = report
  }

  var activeRelayURL: URL? {
    peerRelayURL ?? clientRelayURL
  }

  func start() {
    running = Task { await self.keepConnected() }
  }

  /// Checks the control connection with a ping, and dials again at once if it does not answer soon.
  func resume() async {
    guard !isStopped else { return }
    guard let control else {
      if isDialingControl {
        resumeAfterDial = true
      }
      retryNow()
      wakeFromAway()
      return
    }
    considerMoving()
    let socket = control.socket
    let answered: Bool =
      (try? await within(direct.probe, on: access.clock) { () async throws(SocketError) in
        try await socket.ping()
        return true
      }) ?? false
    guard !answered, !isStopped, !Task.isCancelled else { return }
    if let currentControl, currentControl !== control.session { return }
    retryNow()
    await control.session.close()
  }

  func stop() async {
    isStopped = true
    running?.cancel()
    upgrading?.cancel()
    hearing?.cancel()
    hearingRelay?.cancel()
    if case .waiting(let delay) = retry { delay.cancel() }
    wakeFromAway()
    dialingData?.cancel()
    idleTimer?.cancel()
    for waiter in waiting.values { waiter.resume(returning: nil) }
    waiting = [:]
    await hub.stop()
    await currentControl?.close()
    await data?.close()
    control = nil
    data = nil
  }

  /// Tells the Mac it was removed, if it can be reached now.
  func sayUnpaired() async {
    await currentControl?.send(.unpaired)
  }

  /// The control connection if there is one now.
  package var currentControl: CallerSession? { control?.session }

  /// Waits for the control connection; `nil` once the link is stopped or the waiting task is cancelled.
  func nextControl() async -> CallerSession? {
    if let currentControl { return currentControl }
    if isStopped { return nil }
    nextWaiter += 1
    let id = nextWaiter
    return await withTaskCancellationHandler {
      await withCheckedContinuation { continuation in
        guard !Task.isCancelled else { return continuation.resume(returning: nil) }
        waiting[id] = continuation
      }
    } onCancel: {
      Task { await self.stopWaiting(id) }
    }
  }

  private func stopWaiting(_ id: Int) {
    waiting.removeValue(forKey: id)?.resume(returning: nil)
  }

  /// The connection for a lane, opening the data connection if needed.
  package func session(for lane: Lane) async -> CallerSession? {
    guard let control = await controlSoon() else { return nil }
    guard lane == .data else { return control }
    if let data {
      restartIdleTimer(for: data)
      return data
    }
    if let dialingData { return await dialingData.value }
    let dialing = Task { await self.dialData() }
    dialingData = dialing
    let opened = await dialing.value
    dialingData = nil
    guard !isStopped, let opened else { return nil }
    data = opened
    restartIdleTimer(for: opened)
    Task {
      await opened.ended()
      self.dataEnded(opened)
    }
    return opened
  }

  func restartIdleTimer(for session: CallerSession) {
    idleTimer?.cancel()
    let clock = access.clock
    let idle = access.dataIdle
    idleTimer = Task {
      guard (try? await clock.sleep(for: idle)) != nil else { return }
      await self.closeIfIdle(session)
    }
  }

  private func closeIfIdle(_ session: CallerSession) async {
    guard data === session else { return }
    if await session.isBusy {
      restartIdleTimer(for: session)
      return
    }
    data = nil
    idleTimer = nil
    await session.close()
  }

  private func controlSoon() async -> CallerSession? {
    if let currentControl { return currentControl }
    guard link == .reconnecting, !isStopped else { return nil }
    let limit = access.heartbeat.dialTimeout * 2
    let clock = access.clock
    return await withTaskGroup(of: CallerSession?.self) { group in
      group.addTask { await self.nextControl() }
      group.addTask {
        try? await clock.sleep(for: limit)
        return nil
      }
      let first = await group.next() ?? nil
      group.cancelAll()
      return first
    }
  }

  private func dataEnded(_ session: CallerSession) {
    guard data === session else { return }
    data = nil
    idleTimer?.cancel()
    idleTimer = nil
  }

  /// Moves new data requests to the connection now open, and lets the old one finish what it has.
  func retireData() {
    guard let old = data else { return }
    data = nil
    idleTimer?.cancel()
    idleTimer = nil
    Task { await old.retire() }
  }

  func retryNow() {
    if case .waiting(let delay) = retry { delay.cancel() }
    retry = .immediate
  }

  func connected(_ connection: Connection) async {
    guard !isStopped else {
      await connection.session.close()
      return
    }
    control = connection
    for waiter in waiting.values { waiter.resume(returning: connection.session) }
    waiting = [:]
    await set(.connected(connection.route))
    hear(connection.session)
    considerMoving()
    if access.prewarmData {
      Task { await self.prewarmData() }
    }
    if resumeAfterDial {
      resumeAfterDial = false
      Task { await self.resume() }
    }
  }

  /// Follows the control connection, and the one that replaces it, until one is lost.
  func followControl() async {
    while let current = control?.session {
      await current.ended()
      guard control?.session !== current else { return await lost(current) }
    }
  }

  private func lost(_ session: CallerSession) async {
    guard currentControl === session else { return }
    control = nil
    await data?.close()
    data = nil
    if !isStopped { await set(.reconnecting) }
  }

  func set(_ link: Link) async {
    guard self.link != link else { return }
    self.link = link
    await report(.link(link))
  }
}
