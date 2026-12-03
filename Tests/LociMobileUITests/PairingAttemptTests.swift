import Foundation
import LociModel
import Synchronization
import Testing

@testable import LociMobileUI

/// IP-S15, IP-S16, IP-S18: what scanning and pasting an invite do.
@MainActor
struct PairingAttemptTests {
  /// Accepts with the next scripted outcome and counts the attempts; `gate` holds an attempt open.
  final class ScriptedMacs: PairedMachines {
    let outcomes: Mutex<[PairingFailure?]>
    let accepted = Mutex<[EntityID]>([])
    let gate: AsyncStream<Void>?

    init(_ outcomes: [PairingFailure?], gate: AsyncStream<Void>? = nil) {
      self.outcomes = Mutex(outcomes)
      self.gate = gate
    }

    func macs() -> AsyncStream<[PairedMachine]> { AsyncStream { $0.finish() } }
    func open(_ machine: MachineID) -> any LociModel.Host { AbsentHost() }
    func remove(_ machine: MachineID) async {}
    func nearby() -> AsyncStream<[NearbyMac]> { AsyncStream { $0.yield([]) } }
    func pair(with mac: NearbyMac) -> AsyncStream<PairingStep> { AsyncStream { $0.finish() } }
    func setReach(_ reach: Reach, for machine: MachineID) async {}

    func accept(_ invite: Invite) async throws(PairingFailure) -> Machine {
      accepted.withLock { $0.append(invite.id) }
      if let gate { for await _ in gate { break } }
      let outcome = outcomes.withLock { $0.isEmpty ? nil : $0.removeFirst() }
      if let outcome { throw outcome }
      return invite.from
    }
  }

  static func link(_ id: EntityID = EntityID()) -> String {
    let address = PeerAddress(routeToken: String(repeating: "A", count: 43), publicKey: Data(repeating: 1, count: 32))
    return Invite(
      id: id, name: "MacBook Pro", model: .laptop, address: address!, secret: Data(repeating: 7, count: 32),
      expires: Timestamp(millisecondsSince1970: 4_000_000_000_000))!.link
  }

  @Test func aScannedInvitePairs() async {
    let macs = ScriptedMacs([nil])
    let attempt = PairingAttempt(machines: macs)

    await attempt.scanned(Self.link())

    #expect(macs.accepted.withLock { $0.count } == 1)
    #expect(attempt.state == .connecting)
  }

  @Test func aCodeThatIsNotAnInviteIsPassedOver() async {
    let macs = ScriptedMacs([])
    let attempt = PairingAttempt(machines: macs)

    await attempt.scanned("WIFI:S:Home;T:WPA;P:secret;;")

    #expect(macs.accepted.withLock { $0.isEmpty })
    #expect(attempt.state == .scanning)
  }

  @Test func whileConnectingAnotherSightingIsIgnored() async {
    let (gate, open) = AsyncStream.makeStream(of: Void.self)
    let macs = ScriptedMacs([nil], gate: gate)
    let attempt = PairingAttempt(machines: macs)
    let link = Self.link()

    let first = Task { await attempt.scanned(link) }
    while macs.accepted.withLock({ $0.isEmpty }) { await Task.yield() }
    await attempt.scanned(link)
    await attempt.scanned(Self.link())
    open.yield()
    await first.value

    #expect(macs.accepted.withLock { $0.count } == 1)
  }

  @Test func aFailureSaysWhyAndTheSameCodeIsNotTriedAgain() async {
    let macs = ScriptedMacs([.expired, .olderMac])
    let attempt = PairingAttempt(machines: macs)
    let expired = Self.link()

    await attempt.scanned(expired)
    #expect(attempt.state == .failed(.failure(.expired)))
    await attempt.scanned(expired)
    #expect(macs.accepted.withLock { $0.count } == 1)

    await attempt.scanned(Self.link())
    #expect(attempt.state == .failed(.failure(.olderMac)))
    #expect(macs.accepted.withLock { $0.count } == 2)
  }

  @Test func aCancelledAttemptGoesBackToScanningQuietly() async {
    let attempt = PairingAttempt(machines: ScriptedMacs([.cancelled]))

    await attempt.scanned(Self.link())

    #expect(attempt.state == .scanning)
  }

  @Test func pastingSomethingElseSaysItIsNotAnInviteLink() async {
    let macs = ScriptedMacs([])
    let attempt = PairingAttempt(machines: macs)

    await attempt.pasted("https://example.com")

    #expect(attempt.state == .failed(.notAnInvite))
    #expect(macs.accepted.withLock { $0.isEmpty })
  }

  @Test func pastingTheSameLinkAgainTriesAgain() async {
    let macs = ScriptedMacs([.unreachable, nil])
    let attempt = PairingAttempt(machines: macs)
    let link = Self.link()

    await attempt.pasted(link)
    await attempt.pasted(link)

    #expect(macs.accepted.withLock { $0.count } == 2)
  }

  @Test func everyProblemHasItsOwnSentence() {
    let problems: [PairingProblem] =
      [.notAnInvite] + [.expired, .used, .selfInvite, .declined, .unreachable, .olderMac].map(PairingProblem.failure)

    #expect(Set(problems.map { String(localized: $0.sentence) }).count == problems.count)
  }
}
