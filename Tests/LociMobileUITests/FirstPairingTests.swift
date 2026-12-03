import Foundation
import LociModel
import Synchronization
import Testing

@testable import LociMobileUI

/// LD-S6, LD-S7: a phone opened for the first time looks for Macs on its network, pairs with one by its code, and
/// turns to the scanner when none turns up.
@MainActor
struct FirstPairingTests {
  /// Macs nearby as the test hands them over, and pairings that go as the test says.
  final class NearbyMacs: PairedMachines {
    let found: AsyncStream<[NearbyMac]>
    let find: AsyncStream<[NearbyMac]>.Continuation
    let steps: AsyncStream<PairingStep>
    let step: AsyncStream<PairingStep>.Continuation
    let dropped = Flag()
    let asked = Mutex<[MachineID]>([])

    init() {
      (found, find) = AsyncStream.makeStream()
      let (steps, step) = AsyncStream.makeStream(of: PairingStep.self)
      self.steps = steps
      self.step = step
      step.onTermination = { [dropped] reason in
        if case .cancelled = reason { dropped.raise() }
      }
    }

    func macs() -> AsyncStream<[PairedMachine]> { AsyncStream { $0.finish() } }
    func open(_ machine: MachineID) -> any LociModel.Host { AbsentHost() }
    func accept(_ invite: Invite) async throws(PairingFailure) -> Machine { throw .unreachable }
    func remove(_ machine: MachineID) async {}
    func nearby() -> AsyncStream<[NearbyMac]> { found }
    func pair(with mac: NearbyMac) -> AsyncStream<PairingStep> {
      asked.withLock { $0.append(mac.id) }
      return steps
    }
    func setReach(_ reach: Reach, for machine: MachineID) async {}
  }

  /// Raised once, from any thread.
  final class Flag: Sendable {
    private let value = Mutex(false)
    var raised: Bool { value.withLock { $0 } }
    func raise() { value.withLock { $0 = true } }
  }

  /// Patience that runs out only when the test says.
  final class Patience: Sendable {
    let over: AsyncStream<Void>
    let end: AsyncStream<Void>.Continuation

    init() { (over, end) = AsyncStream.makeStream() }

    func wait(_ duration: Duration) async {
      for await _ in over { return }
    }
  }

  static let studio = NearbyMac(
    name: "Mac Studio", model: .studio,
    address: PeerAddress(routeToken: String(repeating: "A", count: 43), publicKey: Data(repeating: 2, count: 32))!)

  static func settle(_ condition: @MainActor () -> Bool) async {
    for _ in 0..<1000 where !condition() { await Task.yield() }
  }

  @Test func itLooksBeforeAnythingIsFound() {
    let pairing = FirstPairing(machines: NearbyMacs())
    #expect(pairing.stage == .looking)
  }

  @Test func aMacOnTheNetworkRisesAsACard() async {
    let macs = NearbyMacs()
    let pairing = FirstPairing(machines: macs, wait: Patience().wait)
    let looking = Task { await pairing.look() }

    macs.find.yield([Self.studio])
    await Self.settle { pairing.stage == .found }

    #expect(pairing.stage == .found)
    #expect(pairing.nearby == [Self.studio])
    looking.cancel()
  }

  /// LD-S7: no Mac in a few seconds, or no permission to look (nothing is ever found), turns to the scanner.
  @Test func noMacInAFewSecondsTurnsToTheScanner() async {
    let patience = Patience()
    let pairing = FirstPairing(machines: NearbyMacs(), wait: patience.wait)
    let looking = Task { await pairing.look() }

    patience.end.yield()
    await Self.settle { pairing.stage == .scanning }

    #expect(pairing.stage == .scanning)
    looking.cancel()
  }

  @Test func aMacFoundWhileScanningStillRisesAsACard() async {
    let macs = NearbyMacs()
    let patience = Patience()
    let pairing = FirstPairing(machines: macs, wait: patience.wait)
    let looking = Task { await pairing.look() }
    patience.end.yield()
    await Self.settle { pairing.stage == .scanning }

    macs.find.yield([Self.studio])
    await Self.settle { pairing.stage == .found }

    #expect(pairing.stage == .found)
    looking.cancel()
  }

  @Test func theScannerChosenStaysWhenAMacTurnsUp() async {
    let macs = NearbyMacs()
    let pairing = FirstPairing(machines: macs, wait: Patience().wait)
    let looking = Task { await pairing.look() }

    pairing.scan()
    macs.find.yield([Self.studio])
    await Self.settle { pairing.nearby == [Self.studio] }

    #expect(pairing.stage == .scanning)
    looking.cancel()
  }

  @Test func choosingAMacShowsItsCodeThenPairs() async {
    let macs = NearbyMacs()
    let pairing = FirstPairing(machines: macs, wait: Patience().wait)
    let code = PairingCode(4817)

    let pairs = Task { await pairing.pair(with: Self.studio) }
    await Self.settle { pairing.stage == .code(Self.studio, nil) }
    macs.step.yield(.code(code))
    await Self.settle { pairing.stage == .code(Self.studio, code) }
    #expect(pairing.stage == .code(Self.studio, code))

    macs.step.yield(.paired(Self.studio.machine))
    await pairs.value
    #expect(pairing.stage == .paired(Self.studio, code))
    #expect(pairing.holding)
  }

  @Test func aMacThatSaysNoLeavesTheCardsWithoutAWord() async {
    let macs = NearbyMacs()
    let pairing = FirstPairing(machines: macs, wait: Patience().wait)
    let looking = Task { await pairing.look() }
    macs.find.yield([Self.studio])
    await Self.settle { pairing.stage == .found }

    let pairs = Task { await pairing.pair(with: Self.studio) }
    macs.step.yield(.failed(.declined))
    await pairs.value

    #expect(pairing.stage == .found)
    #expect(pairing.problem == nil)
    #expect(!pairing.holding)
    looking.cancel()
  }

  @Test func aMacWithAnOlderLociSaysWhyUnderTheCards() async {
    let macs = NearbyMacs()
    let pairing = FirstPairing(machines: macs, wait: Patience().wait)
    let looking = Task { await pairing.look() }
    macs.find.yield([Self.studio])
    await Self.settle { pairing.stage == .found }

    let pairs = Task { await pairing.pair(with: Self.studio) }
    macs.step.yield(.failed(.olderMac))
    await pairs.value

    #expect(pairing.stage == .found)
    #expect(pairing.problem == .failure(.olderMac))
    looking.cancel()
  }

  @Test func givingUpOnTheCodeCancelsItOnBothSidesAndGoesBackToTheCards() async {
    let macs = NearbyMacs()
    let pairing = FirstPairing(machines: macs, wait: Patience().wait)
    let looking = Task { await pairing.look() }
    macs.find.yield([Self.studio])
    await Self.settle { pairing.stage == .found }

    let pairs = Task { await pairing.pair(with: Self.studio) }
    macs.step.yield(.code(PairingCode(1234)))
    await Self.settle { pairing.stage == .code(Self.studio, PairingCode(1234)) }
    pairs.cancel()
    await pairs.value

    #expect(pairing.stage == .found)
    #expect(macs.dropped.raised)
    looking.cancel()
  }
}
