import Foundation
import LociModel
import LociRemote

/// Reaching the relay: where it is, how to dial it, and how patient to be.
public struct RelayAccess: Sendable {
  public let relay: Relay
  package let dialer: any SocketDialer
  package let heartbeat: Heartbeat
  package let backoff: Backoff
  package let clock: any Clock<Duration>
  package let random: @Sendable () -> Double
  /// How long the data connection stays open with no request started and none in flight.
  let dataIdle: Duration

  public init(
    relay: Relay, dialer: any SocketDialer, heartbeat: Heartbeat = Heartbeat(), backoff: Backoff = Backoff(),
    clock: any Clock<Duration> = ContinuousClock(), random: @escaping @Sendable () -> Double = { .random(in: 0..<1) },
    dataIdle: Duration = .seconds(60)
  ) {
    self.dataIdle = dataIdle
    self.relay = relay
    self.dialer = dialer
    self.heartbeat = heartbeat
    self.backoff = backoff
    self.clock = clock
    self.random = random
  }

  package func open(_ address: PeerAddress) async throws(SocketError) -> any WebSocket {
    try await RelayClient.open(relay, token: address.routeToken, dialer: dialer, heartbeat: heartbeat, clock: clock)
  }

  func pause(attempt: Int) async {
    try? await clock.sleep(for: backoff.delay(attempt: attempt, random: random()))
  }
}

/// Reaching Macs on the same network: finding them, dialing them, and noticing when the network changes.
public struct DirectAccess: Sendable {
  package let discovery: any NearbyDiscovery
  package let changes: any NetworkChanges
  /// How long a direct dial, handshake included, may take before the relay is tried instead.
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
}

/// The connections to one paired Mac. The control connection is kept up for as long as the Mac is in the
/// roster, dialed again after each loss: straight to the Mac when it is seen on the same network, then at the
/// addresses it gave, through the relay otherwise unless its reach is local only. A connection moves to a closer
/// way as soon as one turns up: from the relay to a tunnel or the same network, from a tunnel to the same
/// network. The data connection is opened when bytes are needed, the same way the control connection goes, and
/// closed once no request has started on it for `dataIdle` and none is in flight.
package actor PeerLink {
  struct Connection {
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

  enum Dialed {
    case connected(Connection)
    case refused
    case away
    case failed
  }

  let peer: PairedPeer
  let identity: Identity
  let key: DeviceKey
  let access: RelayAccess
  let direct: DirectAccess
  let report: @Sendable (PeerEvent) async -> Void
  nonisolated let hub = RemoteHub()
  private(set) var link = Link.reconnecting
  var reach: Reach
  /// The Mac as last seen on the local network; `nil` while it is not there.
  var sighting: Sighting?
  /// Where the Mac last said it can be dialed straight, kept in the roster.
  var addresses: [DirectAddress]
  var hearing: Task<Void, Never>?
  var control: Connection?
  var data: CallerSession?
  var dialingData: Task<CallerSession?, Never>?
  var idleTimer: Task<Void, Never>?
  var upgrading: Task<Void, Never>?
  var waiting: [Int: CheckedContinuation<CallerSession?, Never>] = [:]
  var nextWaiter = 0
  var running: Task<Void, Never>?
  var retry = Retry.backoff
  var awayWaiter: CheckedContinuation<Void, Never>?
  var isStopped = false

  init(
    peer: PairedPeer, identity: Identity, key: DeviceKey, access: RelayAccess, direct: DirectAccess,
    sighting: Sighting?, report: @escaping @Sendable (PeerEvent) async -> Void
  ) {
    self.peer = peer
    self.identity = identity
    self.key = key
    self.access = access
    self.direct = direct
    self.sighting = sighting
    addresses = peer.addresses
    reach = peer.reach
    self.report = report
  }

  func start() {
    running = Task { await self.keepConnected() }
  }

  /// Checks the control connection with a ping, and dials again at once if it does not answer soon.
  func resume() async {
    guard !isStopped else { return }
    guard let control else {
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

  /// The connection for a lane, opening the data connection if needed. While the control connection is
  /// being dialed, waits for it as long as one dial may take; `nil` once the Mac is known to be unreachable.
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

  private func restartIdleTimer(for session: CallerSession) {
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
