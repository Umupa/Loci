import Foundation
import LociModel
import Testing

@testable import LociUI

/// LD-S2, LD-S5: where each device sits on settings' network map, and how it is wired to this Mac.
struct NetworkLayoutTests {
  static let phone = Phone(id: PhoneID(publicKey: Data(repeating: 9, count: 32)), name: "iPhone")
  static let office = Machine(id: FakeMachines.id(5), name: "办公室 Mac", model: .iMac)

  static func roster(studio: LociModel.Link, mini: LociModel.Link = .offline, phone: Route? = nil) -> Roster {
    Roster(
      this: FakeMachines.thisMac,
      paired: [
        PairedMachine(machine: FakeMachines.studio, link: studio),
        PairedMachine(machine: FakeMachines.mini, link: mini),
      ],
      phones: [RosterPhone(phone: Self.phone, route: phone)])
  }

  static func node(_ peer: Peer, in layout: NetworkLayout) throws -> NetworkLayout.Node {
    try #require(layout.nodes.first { $0.peer == peer })
  }

  @Test func aDeviceOnTheSameNetworkSitsInTheOvalOnAStraightWire() throws {
    let layout = NetworkLayout(Self.roster(studio: .connected(.direct)))
    let studio = try Self.node(.mac(FakeMachines.studio.id), in: layout)

    #expect(NetworkLayout.oval.contains(studio.place))
    #expect(studio.route == .direct)
    #expect(!studio.faded)
  }

  @Test func aDeviceReachedThroughTheRelaySitsOutsideTheOvalOverTheGlobe() throws {
    let layout = NetworkLayout(Self.roster(studio: .connected(.relay)))
    let studio = try Self.node(.mac(FakeMachines.studio.id), in: layout)

    #expect(!NetworkLayout.oval.contains(studio.place))
    #expect(studio.route == .relay)
    #expect(layout.globeInUse)
  }

  @Test func aDeviceReachedThroughATunnelSitsOutsideTheOvalOnAStraightWireAwayFromTheGlobe() throws {
    let layout = NetworkLayout(Self.roster(studio: .connected(.tunnel)))
    let studio = try Self.node(.mac(FakeMachines.studio.id), in: layout)

    #expect(!NetworkLayout.oval.contains(studio.place))
    #expect(studio.place.x < NetworkLayout.this.x)
    #expect(NetworkLayout.wire(.tunnel, to: studio.place).count == 1)
    #expect(!layout.globeInUse)
  }

  @Test(arguments: [LociModel.Link.offline, .reconnecting, .away])
  func aDeviceThatCannotBeReachedIsFadedOutsideTheOvalWithNoWire(link: LociModel.Link) throws {
    let layout = NetworkLayout(Self.roster(studio: link))
    let studio = try Self.node(.mac(FakeMachines.studio.id), in: layout)

    #expect(!NetworkLayout.oval.contains(studio.place))
    #expect(studio.route == nil)
    #expect(studio.faded)
    #expect(!layout.globeInUse)
  }

  @Test func aPhoneIsPlacedByTheRouteItIsOn() throws {
    let near = try Self.node(.phone(Self.phone.id), in: NetworkLayout(Self.roster(studio: .offline, phone: .direct)))
    let away = try Self.node(.phone(Self.phone.id), in: NetworkLayout(Self.roster(studio: .offline, phone: nil)))

    #expect(near.route == .direct)
    #expect(away.route == nil)
    #expect(away.faded)
  }

  @Test func comingOntoTheSameNetworkMovesADeviceIntoTheOval() throws {
    let before = try Self.node(
      .mac(FakeMachines.mini.id), in: NetworkLayout(Self.roster(studio: .connected(.direct), mini: .connected(.relay))))
    let after = try Self.node(
      .mac(FakeMachines.mini.id), in: NetworkLayout(Self.roster(studio: .connected(.direct), mini: .connected(.direct)))
    )

    #expect(!NetworkLayout.oval.contains(before.place))
    #expect(NetworkLayout.oval.contains(after.place))
  }

  @Test func thisMacIsInTheMiddleOfTheOval() {
    #expect(NetworkLayout.this.x == NetworkLayout.oval.center.x)
    #expect(NetworkLayout.oval.contains(NetworkLayout.this))
  }

  @Test func noTwoDevicesShareAPlace() {
    let many = Roster(
      this: FakeMachines.thisMac,
      paired: (10..<20).map {
        PairedMachine(
          machine: Machine(id: FakeMachines.id($0), name: "\($0)", model: .mini),
          link: $0.isMultiple(of: 2) ? .connected(.direct) : .connected(.relay))
      },
      phones: [RosterPhone(phone: Self.phone, route: .relay)])
    let places = NetworkLayout(many).nodes.map { "\($0.place.x),\($0.place.y)" }

    #expect(Set(places).count == places.count)
  }

  @Test func macsComeBeforePhonesAsInTheList() {
    let layout = NetworkLayout(Self.roster(studio: .connected(.direct), phone: .direct))

    #expect(
      layout.nodes.map(\.peer) == [.mac(FakeMachines.studio.id), .mac(FakeMachines.mini.id), .phone(Self.phone.id)])
  }
}

extension NetworkLayoutTests {
  /// A name about as wide as it is drawn, around where the layout centers it.
  static func label(_ name: String, at center: CGPoint) -> CGRect {
    let width = CGFloat(name.count) * 7 + 8
    return CGRect(
      x: center.x - width / 2, y: center.y - NetworkLayout.labelHeight / 2, width: width,
      height: NetworkLayout.labelHeight)
  }

  static func crowded(direct: Int, relay: Int = 1) -> Roster {
    Roster(
      this: FakeMachines.thisMac,
      paired: (0..<(direct + relay)).map {
        PairedMachine(
          machine: Machine(id: FakeMachines.id(UInt8(20 + $0)), name: "Mac Studio", model: .studio),
          link: $0 < direct ? .connected(.direct) : .connected(.relay))
      },
      phones: [RosterPhone(phone: Self.phone, route: .direct)])
  }

  @Test(arguments: 1...5)
  func noNameLiesOnAnotherDevicesWire(direct: Int) {
    let layout = NetworkLayout(Self.crowded(direct: direct))
    let names =
      layout.nodes.map { ($0.peer as Peer?, Self.label($0.name, at: NetworkLayout.label(of: $0.place))) }
      + [(nil, Self.label(FakeMachines.thisMac.name, at: NetworkLayout.thisLabel))]

    for node in layout.nodes {
      guard let route = node.route else { continue }
      let wire = NetworkLayout.wire(route, to: node.place)
      for (owner, frame) in names where owner != node.peer {
        let crossing = (0...100).map { NetworkLayout.point(on: wire, at: Double($0) / 100) }.first(
          where: frame.contains)
        #expect(crossing == nil, "the wire to \(node.name) crosses the name of \(String(describing: owner))")
      }
    }
  }

  @Test(arguments: 1...5)
  func noDeviceSitsOnAnotherDevicesWire(direct: Int) {
    let layout = NetworkLayout(Self.crowded(direct: direct))

    for node in layout.nodes {
      guard let route = node.route else { continue }
      let wire = NetworkLayout.wire(route, to: node.place)
      for other in layout.nodes where other.peer != node.peer {
        let near = (0...100).map { NetworkLayout.point(on: wire, at: Double($0) / 100) }.contains {
          hypot($0.x - other.place.x, $0.y - other.place.y) < NetworkLayout.radius
        }
        #expect(!near, "the wire to \(node.name) runs over another device")
      }
    }
  }
}
