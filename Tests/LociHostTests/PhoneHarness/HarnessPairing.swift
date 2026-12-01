import Foundation
import LociClient
import LociModel
import LociRemote

@testable import LociHost

/// A second Mac on the real relay whose Loci predates phones: it cannot read a phone's hello and ends the
/// handshake as a protocol error, as every Loci does with a hello it cannot read.
final class OlderMac: Sendable {
  static let name = "Old Studio"

  let key: DeviceKey
  private let serving: Task<Void, Never>

  /// Returns once the relay has taken the Mac, so an invite to it reaches it at once.
  init(on relay: Relay) async throws {
    let key = try DeviceKey()
    self.key = key
    let events = RelayAgent(relay: relay, token: key.routeToken, dialer: NetworkDialer()).run()
    let (registered, registration) = AsyncStream.makeStream(of: Void.self)
    let serving = Task {
      for await event in events {
        switch event {
        case .registered: registration.yield()
        case .connection(let socket):
          Task {
            _ = try? await socket.receive()
            await socket.close(code: 1002)
          }
        case .disconnected, .stopped: continue
        }
      }
    }
    self.serving = serving
    guard await firstOf(registered, within: .seconds(15), where: { _ in true }) != nil else {
      serving.cancel()
      throw HarnessFailure("the relay did not take the older Mac")
    }
  }

  func invite() throws -> Invite {
    let expires = Timestamp(millisecondsSince1970: Timestamp(.now).millisecondsSince1970 + MachinesService.inviteLife)
    guard
      let invite = Invite(
        id: EntityID(), name: Self.name, model: .studio, address: key.address,
        secret: Data((0..<32).map { _ in UInt8.random(in: 0...255) }), expires: expires)
    else { throw HarnessFailure("no invite for the older Mac") }
    return invite
  }

  func stop() {
    serving.cancel()
  }
}

extension HarnessMac {
  /// An invite of this Mac whose time ran out a minute ago, as a link kept too long.
  func expiredInvite() async throws -> Invite {
    let fresh = try await invite()
    guard
      let expired = Invite(
        id: fresh.id, name: fresh.from.name, model: fresh.from.model, address: fresh.address, secret: fresh.secret,
        expires: Timestamp(millisecondsSince1970: Timestamp(.now).millisecondsSince1970 - 60_000))
    else { throw HarnessFailure("no expired invite") }
    return expired
  }

  /// An invite another phone has already paired with; that phone is then removed, so only the invite is spent.
  func usedInvite() async throws -> Invite {
    let invite = try await invite()
    let key = try DeviceKey()
    let phone = Phone(id: PhoneID(publicKey: key.publicKey), name: "Other iPhone")
    let place = Place()
    defer { place.remove() }
    let other = PairedMacs(
      as: .phone(phone), key: key, access: RelayAccess(relay: relay, dialer: NetworkDialer()),
      folder: MachineFolder(root: place.root), now: { Timestamp(.now) })
    _ = try await other.accept(invite)
    let deadline = ContinuousClock.now + .seconds(10)
    while await !pairedPhones().contains(where: { $0.phone.id == phone.id }) {
      guard ContinuousClock.now < deadline else { throw HarnessFailure("the other phone never paired") }
      try await Task.sleep(for: .milliseconds(100))
    }
    await service?.remove(phone.id)
    return invite
  }

  /// An invite to a Mac whose Loci predates phones, started the first time it is asked for.
  func olderMacInvite() async throws -> Invite {
    if let olderMac { return try olderMac.invite() }
    let older = try await OlderMac(on: relay)
    olderMac = older
    return try older.invite()
  }
}

extension HarnessCommand {
  /// Invites that cannot pair, each for its own reason.
  static let pairing: [HarnessCommand] = [
    replying("expired-invite") { mac, _ in try await mac.expiredInvite().link },
    replying("used-invite") { mac, _ in try await mac.usedInvite().link },
    replying("older-mac-invite") { mac, _ in try await mac.olderMacInvite().link },
  ]
}
