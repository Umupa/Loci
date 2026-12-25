import Foundation
import LociClient
import LociModel
import LociRemote
import LociStore

/// Serves this Mac's host to the paired Macs and phones that open it, and knows the way each connection goes. A
/// session lasts until its connection ends or its caller is removed, which ends every session of that caller at
/// once.
actor Gateway {
  private struct Served {
    let session: GatewaySession
    let route: Route
    /// Later connections have larger numbers.
    let order: Int
  }

  private let host: any LociModel.Host
  private let uploads: UploadFolder
  private let newID: @Sendable () -> EntityID
  private let unpaired: @Sendable (CallerID) async -> Void
  private let addresses: @Sendable () -> AsyncStream<[DirectAddress]>
  private let relayAddresses: @Sendable () -> AsyncStream<[String]>
  private var sessions: [CallerID: [ObjectIdentifier: Served]] = [:]
  private var routeWatchers: [Int: AsyncStream<[PhoneID: Route]>.Continuation] = [:]
  private var nextWatcher = 0
  private var served = 0

  /// `unpaired` runs when a caller says it removed this Mac; `addresses` is where this Mac can be dialed straight,
  /// fed to each caller that follows it.
  init(
    host: any LociModel.Host, uploads: UploadFolder, newID: @escaping @Sendable () -> EntityID,
    addresses: @escaping @Sendable () -> AsyncStream<[DirectAddress]> = { AsyncStream { $0.yield([]) } },
    relayAddresses: @escaping @Sendable () -> AsyncStream<[String]> = { AsyncStream { $0.yield([]) } },
    unpaired: @escaping @Sendable (CallerID) async -> Void
  ) {
    self.addresses = addresses
    self.relayAddresses = relayAddresses
    self.host = host
    self.uploads = uploads
    self.newID = newID
    self.unpaired = unpaired
  }

  /// Serves one connection, which came over `route`, until it ends.
  func serve(_ answered: Answered, via route: Route) async {
    let peer = answered.caller.id
    let version = answered.callerCapabilities.map { String($0.protocolVersion) } ?? "before the exchange"
    MachinesService.log.info(
      "serving \(String(describing: peer), privacy: .public), protocol \(version, privacy: .public)")
    let session = GatewaySession(
      peer: peer, channel: answered.channel, host: host, uploads: uploads, newID: newID,
      addresses: addresses, relayAddresses: relayAddresses, unpaired: unpaired)
    let key = ObjectIdentifier(session)
    served += 1
    sessions[peer, default: [:]][key] = Served(session: session, route: route, order: served)
    publishRoutes()
    await session.serve()
    sessions[peer]?[key] = nil
    publishRoutes()
  }

  /// Tells a removed caller it was removed and closes all its connections.
  func disconnect(_ peer: CallerID) async {
    let ending = sessions.removeValue(forKey: peer) ?? [:]
    publishRoutes()
    for served in ending.values { await served.session.unpair() }
  }

  /// The way each connected phone is connected now, then again whenever it changes: the way of its newest
  /// connection, since a phone that moved has dialed again while its old connection may linger until it times out.
  func phoneRoutes() -> AsyncStream<[PhoneID: Route]> {
    let (routes, continuation) = AsyncStream.makeStream(
      of: [PhoneID: Route].self, bufferingPolicy: .bufferingNewest(1))
    nextWatcher += 1
    let id = nextWatcher
    routeWatchers[id] = continuation
    continuation.yield(currentRoutes)
    continuation.onTermination = { _ in Task { await self.dropWatcher(id) } }
    return routes
  }

  private func dropWatcher(_ id: Int) {
    routeWatchers[id] = nil
  }

  private var currentRoutes: [PhoneID: Route] {
    var routes: [PhoneID: Route] = [:]
    for (caller, served) in sessions {
      guard case .phone(let phone) = caller, let newest = served.values.max(by: { $0.order < $1.order }) else {
        continue
      }
      routes[phone] = newest.route
    }
    return routes
  }

  private func publishRoutes() {
    let routes = currentRoutes
    for watcher in routeWatchers.values { watcher.yield(routes) }
  }

  func sessionCount(of peer: CallerID) -> Int {
    sessions[peer]?.count ?? 0
  }
}
