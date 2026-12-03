import Foundation
import LociClient
import LociModel
import LociRemote
import LociStore
import LociTestSupport
import Testing

@testable import LociHost

/// R-S13, IP-S15: a code is shown only once the Mac can be reached through it. A phone scanning the code of a
/// Mac that has just started then pairs at once, instead of being told it cannot reach that Mac.
@Suite(.timeLimit(.minutes(1)))
struct InviteReadyTests {
  @Test func anInviteIsMadeOnceTheMacIsOnTheRelayAndPairsAtOnce() async throws {
    let relay = LoopbackRelay()
    await relay.holdRegistrations()
    let mac = try await Self.mac(on: relay, clock: ContinuousClock())
    defer { Task { await mac.close() } }

    let made = Flag()
    let making = Task {
      let invite = try await mac.service.invite()
      made.set()
      return invite
    }
    try await Task.sleep(for: .milliseconds(300))
    let madeEarly = made.isSet
    await relay.releaseRegistrations()
    let invite = try await making.value

    #expect(!madeEarly, "the invite was made before the relay took the Mac")
    let phone = try TestPhone("iPhone", relay: relay)
    try await phone.pair(with: invite)
    #expect(await firstOf(mac.service.roster()) { $0.phones.map(\.phone) == [phone.phone] } != nil)
  }

  @Test func aMacThatCannotGetOntoTheRelayMakesNoInvite() async throws {
    let relay = LoopbackRelay()
    await relay.holdRegistrations()
    let clock = ManualClock()
    let mac = try await Self.mac(on: relay, clock: clock)
    defer {
      Task {
        await relay.releaseRegistrations()
        await mac.close()
      }
    }

    let making = Task { () -> PairingFailure? in
      do throws(PairingFailure) {
        _ = try await mac.service.invite()
        return nil
      } catch {
        return error
      }
    }
    for _ in 0..<200 where !clock.remainingSleeps.contains(MachinesService.relayPatience) {
      try await Task.sleep(for: .milliseconds(10))
    }
    clock.advance(by: MachinesService.relayPatience)

    try await Task.sleep(for: .milliseconds(200))
    making.cancel()
    #expect(await making.value == .unreachable)
  }

  struct StartedMac {
    let service: MachinesService
    let local: LocalHost
    let place: Place

    func close() async {
      await service.stop()
      await local.close()
      place.remove()
    }
  }

  /// A Mac that has started serving, whether or not the relay has taken it yet.
  static func mac(on relay: LoopbackRelay, clock: any Clock<Duration>) async throws -> StartedMac {
    let place = Place()
    let local = try await LocalHost.start(
      root: place.root, database: place.database, environment: TestWorld().environment)
    let key = try DeviceKey()
    let folder = MachineFolder(root: place.root.appending(path: ".machines"))
    let service = MachinesService(
      this: Machine(id: key.machineID, name: "Mac Studio", model: .studio), key: key, local: local,
      access: RelayAccess(
        relay: relay.relay, dialer: relay, heartbeat: TwoMacs.quick, backoff: TwoMacs.soon, clock: clock),
      folder: folder, phones: PairedPhones(root: folder.root), discovery: NoNetworkNearby(),
      sleepGuard: RecordedSleep(), now: { Timestamp(.now) }, newID: { EntityID() })
    await service.start()
    return StartedMac(service: service, local: local, place: place)
  }
}
