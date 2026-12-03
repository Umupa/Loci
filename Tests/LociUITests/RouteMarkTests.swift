import Foundation
import LociModel
import Testing

@testable import LociUI

/// LD-S5: the small mark of a route, the same wherever it shows.
@MainActor
struct RouteMarkTests {
  @Test func theDotRunsFasterOnADirectRouteThanThroughTheRelay() {
    #expect(RoutePulse.period(.direct) < RoutePulse.period(.relay))
  }

  @Test func theDotGoesAroundAndStartsAgain() {
    let period = RoutePulse.period(.direct)
    let start = Date(timeIntervalSinceReferenceDate: 0)

    #expect(RoutePulse.progress(.direct, at: start, reduced: false) == 0)
    #expect(abs(RoutePulse.progress(.direct, at: start.addingTimeInterval(period / 4), reduced: false) - 0.25) < 1e-9)
    #expect(abs(RoutePulse.progress(.direct, at: start.addingTimeInterval(period * 1.5), reduced: false) - 0.5) < 1e-9)
  }

  @Test func withReducedMotionTheDotStaysInTheMiddle() {
    let later = Date(timeIntervalSinceReferenceDate: 12.3)

    #expect(RoutePulse.progress(.relay, at: later, reduced: true) == 0.5)
  }

  @Test func aWireRunsFromOneEndToTheOther() {
    let wire = Curve(
      from: CGPoint(x: 6, y: 13), to: CGPoint(x: 28, y: 13), through: CGPoint(x: 10, y: 3), CGPoint(x: 24, y: 3))

    #expect(wire.point(at: 0) == CGPoint(x: 6, y: 13))
    #expect(wire.point(at: 1) == CGPoint(x: 28, y: 13))
    #expect(wire.point(at: 0.5).y < 13)
  }

  @Test func aStraightWireIsWalkedEvenly() {
    let wire = Curve(from: CGPoint(x: 0, y: 0), to: CGPoint(x: 20, y: 0))

    #expect(abs(wire.point(at: 0.25).x - 5) < 1e-9)
  }

  @Test func onlyAnotherMacThatCannotBeReachedOnThisNetworkIsAway() {
    let choice = { (link: LociModel.Link?) in
      MachineChoice(
        roster: Roster(this: FakeMachines.thisMac, paired: []), shown: FakeMachines.studio, link: link,
        menuOpen: false, openMenu: {}, addMac: {}, addPhone: {}, remove: { _ in }, removePhone: { _ in },
        acceptInvite: { _ in })
    }

    #expect(choice(.away).away)
    #expect(choice(.away).offline != nil)
    #expect(!choice(.offline).away)
    #expect(!choice(nil).away)
  }

  @Test func otherMacsInTheMenuEndInTheMarkOfTheirRoute() {
    let roster = Roster(
      this: FakeMachines.thisMac,
      paired: [
        PairedMachine(machine: FakeMachines.studio, link: .connected(.direct)),
        PairedMachine(machine: FakeMachines.mini, link: .offline),
      ])
    let items = MachineMenu(roster: roster, current: FakeMachines.thisMac.id, choose: { _ in }, close: {}).items

    #expect(items.map(\.accessory) == [nil, .route(.direct), .route(nil), nil])
  }
}
