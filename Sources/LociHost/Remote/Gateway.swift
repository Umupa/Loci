import Foundation
import LociClient
import LociModel
import LociRemote
import LociStore

/// Serves this Mac's host to the paired Macs and phones that open it. A session lasts until its connection
/// ends or its caller is removed, which ends every session of that caller at once.
actor Gateway {
  private let host: any LociModel.Host
  private let uploads: UploadFolder
  private let newID: @Sendable () -> EntityID
  private let unpaired: @Sendable (CallerID) async -> Void
  private let phones: PhoneHooks
  private var sessions: [CallerID: [ObjectIdentifier: GatewaySession]] = [:]

  /// `unpaired` runs when a caller says it removed this Mac.
  init(
    host: any LociModel.Host, uploads: UploadFolder, newID: @escaping @Sendable () -> EntityID,
    phones: PhoneHooks = PhoneHooks(), unpaired: @escaping @Sendable (CallerID) async -> Void
  ) {
    self.phones = phones
    self.host = host
    self.uploads = uploads
    self.newID = newID
    self.unpaired = unpaired
  }

  /// Serves one connection until it ends.
  func serve(_ answered: Answered) async {
    let peer = answered.caller.id
    let version = answered.callerCapabilities.map { String($0.protocolVersion) } ?? "before the exchange"
    MachinesService.log.info(
      "serving \(String(describing: peer), privacy: .public), protocol \(version, privacy: .public)")
    let session = GatewaySession(
      peer: peer, channel: answered.channel, host: host, uploads: uploads, newID: newID, phones: phones,
      unpaired: unpaired)
    let key = ObjectIdentifier(session)
    sessions[peer, default: [:]][key] = session
    await session.serve()
    sessions[peer]?[key] = nil
  }

  /// Tells a removed caller it was removed and closes all its connections.
  func disconnect(_ peer: CallerID) async {
    for session in (sessions.removeValue(forKey: peer) ?? [:]).values { await session.unpair() }
  }

  func sessionCount(of peer: CallerID) -> Int {
    sessions[peer]?.count ?? 0
  }
}
