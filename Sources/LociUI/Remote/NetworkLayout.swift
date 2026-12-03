import LociModel
import SwiftUI

/// A Mac or a phone in the pairing list.
enum Peer: Hashable {
  case mac(MachineID)
  case phone(PhoneID)
}

/// An upright ellipse: the network this Mac is on, on settings' map.
struct Oval: Hashable {
  let center: CGPoint
  let radii: CGSize

  var frame: CGRect {
    CGRect(x: center.x - radii.width, y: center.y - radii.height, width: radii.width * 2, height: radii.height * 2)
  }

  func contains(_ point: CGPoint) -> Bool {
    let x = (point.x - center.x) / radii.width
    let y = (point.y - center.y) / radii.height
    return x * x + y * y < 1
  }
}

/// Where everything sits on settings' network map, in its own points: this Mac in the middle of the oval of its
/// network; the devices on the same network in the oval on a straight wire; the ones reached through a tunnel
/// outside it on the upper left, on a straight wire through a tube; the ones reached through the relay outside it,
/// wired over the globe; the ones that cannot be reached outside it, faded and not wired. Macs come before phones,
/// as in the list under the map.
struct NetworkLayout: Hashable {
  struct Node: Hashable, Identifiable {
    let peer: Peer
    let name: String
    let symbol: String
    let place: CGPoint
    /// `nil` when it cannot be reached now.
    let route: Route?

    var id: Peer { peer }
    var faded: Bool { route == nil }
  }

  static let size = CGSize(width: 576, height: 280)
  static let oval = Oval(center: CGPoint(x: 236, y: 132), radii: CGSize(width: 212, height: 62))
  static let this = CGPoint(x: 236, y: 100)
  static let globe = CGPoint(x: 404, y: 26)
  /// The network's own mark, in the oval's upper left, where no wire runs.
  static let network = CGPoint(x: 120, y: 104)
  static let thisRadius: CGFloat = 26
  static let radius: CGFloat = 20
  /// How far a name sits from the middle of its device, under it, or over this Mac.
  static let labelDrop: CGFloat = 13
  static let labelHeight: CGFloat = 16

  /// The arc in the oval's lower half the devices on this network are spread along, so every wire runs down from
  /// this Mac and every name hangs below its device, outside the wires.
  private static let arc = CGSize(width: 190, height: 48)
  /// Outside the oval under the globe, then low on the right for the ones that cannot be reached.
  private static let relayed = [CGPoint(x: 500, y: 112), CGPoint(x: 548, y: 178)]
  /// Outside the oval on the upper left, clear of the network's mark, for the ones reached through a tunnel.
  private static let tunneled = [CGPoint(x: 64, y: 34), CGPoint(x: 150, y: 24)]
  private static let unreached = [CGPoint(x: 470, y: 226), CGPoint(x: 400, y: 236)]

  let nodes: [Node]

  init(_ roster: Roster) {
    let devices =
      roster.paired.map { ($0.id, $0.machine.name, Symbols.machine($0.machine.model), $0.link.route) }
      .map { (Peer.mac($0.0), $0.1, $0.2, $0.3) }
      + roster.phones.map { (Peer.phone($0.id), $0.name, Symbols.phone, $0.route) }
    let nearby = devices.filter { $0.3 == .direct }.count
    var near = 0
    var far = 0
    var tube = 0
    var lost = 0
    nodes = devices.map { peer, name, symbol, route in
      let place: CGPoint
      switch route {
      case .direct:
        place = Self.onArc(near, of: nearby)
        near += 1
      case .tunnel:
        place = Self.slot(tube, of: Self.tunneled, drift: CGSize(width: 14, height: 4))
        tube += 1
      case .relay:
        place = Self.slot(far, of: Self.relayed, drift: CGSize(width: -10, height: 6))
        far += 1
      case nil:
        place = Self.slot(lost, of: Self.unreached, drift: CGSize(width: -10, height: -6))
        lost += 1
      }
      return Node(peer: peer, name: name, symbol: symbol, place: place, route: route)
    }
  }

  /// Where a device's name is centered: under it, outside the oval's wires.
  static func label(of place: CGPoint) -> CGPoint {
    CGPoint(x: place.x, y: place.y + radius + labelDrop)
  }

  /// Where this Mac's name is centered: over it, clear of the wires running down from it.
  static let thisLabel = CGPoint(x: this.x, y: this.y - thisRadius - labelDrop)

  /// The `index`th of `count` devices on this network, spread evenly along the lower arc from left to right.
  private static func onArc(_ index: Int, of count: Int) -> CGPoint {
    let spread = count > 3 ? Double.pi * 5 / 6 : Double.pi * 2 / 3
    let angle = count == 1 ? Double.pi / 2 : Double.pi / 2 + spread / 2 - spread * Double(index) / Double(count - 1)
    return CGPoint(x: oval.center.x + arc.width * cos(angle), y: oval.center.y + arc.height * sin(angle))
  }

  /// Whether a wire goes over the globe; it fades when none does.
  var globeInUse: Bool { nodes.contains { $0.route == .relay } }

  /// The wire from this Mac to a device at `place` on `route`: straight, or two arcs meeting at the globe.
  static func wire(_ route: Route, to place: CGPoint) -> [Curve] {
    switch route {
    case .direct, .tunnel:
      return [Curve(from: this, to: place)]
    case .relay:
      let start = CGPoint(x: this.x + thisRadius + 3, y: this.y - 6)
      let up = Curve(
        from: start, to: globe, through: CGPoint(x: start.x + 50, y: start.y - 10), CGPoint(x: globe.x - 40, y: 18))
      let end =
        place.y - radius > globe.y
        ? CGPoint(x: place.x, y: place.y - radius - 3) : CGPoint(x: place.x - radius - 3, y: place.y)
      let down = Curve(
        from: globe, to: end, through: CGPoint(x: globe.x + 34, y: 36), CGPoint(x: end.x - 6, y: min(end.y, 40)))
      return [up, down]
    }
  }

  /// A point `progress` of the way along a wire made of `curves`.
  static func point(on curves: [Curve], at progress: Double) -> CGPoint {
    guard !curves.isEmpty else { return this }
    let scaled = progress * Double(curves.count)
    let index = min(Int(scaled), curves.count - 1)
    return curves[index].point(at: scaled - Double(index))
  }

  private static func slot(_ index: Int, of places: [CGPoint], drift: CGSize) -> CGPoint {
    let place = places[index % places.count]
    let round = CGFloat(index / places.count)
    return CGPoint(x: place.x + drift.width * round, y: place.y + drift.height * round)
  }
}
