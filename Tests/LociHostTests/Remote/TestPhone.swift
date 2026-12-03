import Foundation
import LociClient
import LociModel
import LociRemote

@testable import LociHost

/// A phone in the test process: it pairs by an invite and opens a Mac through the same relay.
struct TestPhone {
  let key: DeviceKey
  let phone: Phone
  let access: RelayAccess

  /// `clock` is the Macs' clock when the phone meets `TwoMacs`.
  init(_ name: String, relay: LoopbackRelay, clock: any Clock<Duration> = ContinuousClock()) throws {
    key = try DeviceKey()
    phone = Phone(id: PhoneID(publicKey: key.publicKey), name: name)
    access = RelayAccess(
      relay: relay.relay, dialer: relay, heartbeat: TwoMacs.quick, backoff: TwoMacs.soon, clock: clock,
      random: { 0 })
  }

  /// Scans the invite and confirms, as a phone does after the handshake.
  func pair(with invite: Invite) async throws {
    let greeted = try await dial(invite.address, purpose: .invite(invite.id), preSharedKey: invite.secret)
    try await greeted.channel.send(PairingVerdict.allowed.encoded)
    await greeted.channel.close()
  }

  /// Opens the Mac's control connection; `unpaired` runs when the Mac says it removed this phone.
  func open(_ mac: TwoMacs.OneMac, unpaired: @escaping @Sendable () -> Void = {}) async throws -> (
    CallerSession, Greeted
  ) {
    let greeted = try await dial(mac.key.address, purpose: .open(.control))
    let session = CallerSession(channel: greeted.channel, capabilities: greeted.peerCapabilities) { unpaired() }
    await session.start()
    return (session, greeted)
  }

  func dial(_ address: PeerAddress, purpose: Purpose, preSharedKey: Data? = nil) async throws -> Greeted {
    try await Greeting.dial(
      try await access.open(address), as: key, phone: phone, to: address, purpose: purpose,
      preSharedKey: preSharedKey)
  }
}
