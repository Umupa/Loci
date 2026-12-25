import LociModel
import SwiftUI

/// Settings' network map, drawn from `NetworkLayout`. A device moving to another network glides into or out of
/// the oval and its wire changes with it; the device under the pointer, here or in the list, is lit in both.
struct NetworkMap: View {
  @Environment(\.reducesMotion) private var reduceMotion
  @Environment(\.controlActiveState) private var activeState
  @Environment(\.pageCovered) private var pageCovered
  let layout: NetworkLayout
  let this: Machine
  @Binding var hovered: Peer?

  private var glide: Animation? {
    reduceMotion ? nil : .timingCurve(0.22, 1, 0.36, 1, duration: 1.1)
  }

  var body: some View {
    ZStack(alignment: .topLeading) {
      network
      ForEach(layout.nodes) { node in wires(to: node) }
      pulses
      globe
      ForEach(layout.nodes) { node in
        Group {
          MapNode(symbol: node.symbol, radius: NetworkLayout.radius, lit: hovered == node.peer)
            .position(node.place)
          MapLabel(name: node.name)
            .position(NetworkLayout.label(of: node.place))
        }
        .opacity(node.faded ? 0.58 : 1)
        .onHover { inside in
          if inside { hovered = node.peer } else if hovered == node.peer { hovered = nil }
        }
      }
      MapNode(symbol: Symbols.machine(this.model), radius: NetworkLayout.thisRadius, lit: true)
        .position(NetworkLayout.this)
      MapLabel(name: this.name, this: true)
        .position(NetworkLayout.thisLabel)
    }
    .frame(width: NetworkLayout.size.width, height: NetworkLayout.size.height, alignment: .topLeading)
    .animation(glide, value: layout)
    .frame(maxWidth: .infinity)
    .accessibilityHidden(true)
  }

  private var network: some View {
    let oval = NetworkLayout.oval
    return ZStack(alignment: .topLeading) {
      Ellipse()
        .fill(Palette.Active.fill.opacity(0.06))
        .overlay {
          Ellipse().stroke(
            Palette.Active.fill.opacity(0.3), style: StrokeStyle(lineWidth: 1, lineCap: .round, dash: [2, 5]))
        }
        .frame(width: oval.frame.width, height: oval.frame.height)
        .position(oval.center)
      Image(systemName: "wifi")
        .font(.system(size: 13, weight: .medium))
        .foregroundStyle(Palette.Active.fill.opacity(0.5))
        .position(NetworkLayout.network)
    }
  }

  private func wires(to node: NetworkLayout.Node) -> some View {
    ZStack(alignment: .topLeading) {
      Wire(route: .direct, end: node.place)
        .trim(from: 0, to: node.route == .direct ? 1 : 0)
        .stroke(Palette.Active.fill, style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
        .opacity(node.route == .direct ? 0.9 : 0)
      Wire(route: .tunnel, end: node.place)
        .trim(from: 0, to: node.route == .tunnel ? 1 : 0)
        .stroke(Palette.Active.fill, style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
        .opacity(node.route == .tunnel ? 0.9 : 0)
      tube(to: node.place)
        .opacity(node.route == .tunnel ? 1 : 0)
      Wire(route: .relay, end: node.place)
        .stroke(Palette.inkFaint, style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [1, 6]))
        .opacity(node.route == .relay ? 0.8 : 0)
    }
    .frame(width: NetworkLayout.size.width, height: NetworkLayout.size.height)
  }

  /// The tube a tunnel's wire runs through, halfway along it and turned with it.
  private func tube(to place: CGPoint) -> some View {
    let this = NetworkLayout.this
    let angle = Angle(radians: atan2(place.y - this.y, place.x - this.x))
    return Capsule(style: .circular)
      .stroke(Palette.inkMuted, lineWidth: 1.2)
      .frame(width: 34, height: 12)
      .rotationEffect(angle)
      .position(this.toward(place, by: 0.5))
  }

  private var pulses: some View {
    let idle = !layout.nodes.contains(where: { $0.route != nil })
    return TimelineView(
      .animation(
        minimumInterval: 1.0 / 30.0,
        paused: reduceMotion || idle || activeState == .inactive || pageCovered)
    ) { timeline in
      Canvas { context, _ in
        for (index, node) in layout.nodes.enumerated() {
          guard let route = node.route else { continue }
          let progress = RoutePulse.progress(
            route, at: timeline.date, reduced: reduceMotion, offset: Double(index) * 0.37)
          let point = NetworkLayout.point(on: NetworkLayout.wire(route, to: node.place), at: progress)
          context.fill(
            Path(ellipseIn: CGRect(x: point.x - 3, y: point.y - 3, width: 6, height: 6)),
            with: .color(route == .relay ? Palette.inkMuted : Palette.Active.fill))
        }
      }
    }
    .frame(width: NetworkLayout.size.width, height: NetworkLayout.size.height)
  }

  private var globe: some View {
    Image(systemName: "globe")
      .font(.system(size: 17, weight: .light))
      .foregroundStyle(Palette.inkMuted)
      .frame(width: 32, height: 32)
      .background(Circle().fill(Palette.canvas))
      .overlay { Circle().strokeBorder(Palette.lineStrong, lineWidth: Size.hairline * 2) }
      .opacity(layout.globeInUse ? 1 : 0.25)
      .position(NetworkLayout.globe)
  }
}

/// The wire to a device, which follows the device as it glides.
private struct Wire: Shape {
  let route: Route
  var end: CGPoint

  var animatableData: AnimatablePair<CGFloat, CGFloat> {
    get { AnimatablePair(end.x, end.y) }
    set { end = CGPoint(x: newValue.first, y: newValue.second) }
  }

  func path(in rect: CGRect) -> Path {
    var path = Path()
    for curve in NetworkLayout.wire(route, to: end) { curve.add(to: &path) }
    return path
  }
}

/// A device on the map: its symbol on a round face. This Mac's face is ringed in amber, as is a device's under the
/// pointer.
private struct MapNode: View {
  let symbol: String
  let radius: CGFloat
  let lit: Bool

  var body: some View {
    Image(systemName: symbol)
      .font(.system(size: radius * 0.72, weight: .light))
      .foregroundStyle(Palette.ink)
      .frame(width: radius * 2, height: radius * 2)
      .background(Circle().fill(Palette.surface))
      .overlay {
        Circle().strokeBorder(lit ? Palette.Active.fill : Palette.lineStrong, lineWidth: lit ? 1.4 : Size.hairline * 2)
      }
      .shadow(color: .black.opacity(0.12), radius: 7, y: 4)
      .animation(Motion.quick, value: lit)
  }
}

/// A device's name on the map; this Mac's is darker.
private struct MapLabel: View {
  let name: String
  var this = false

  var body: some View {
    Text(verbatim: name)
      .font(.system(size: 12, weight: this ? .semibold : .regular))
      .foregroundStyle(this ? Palette.ink : Palette.inkMuted)
      .lineLimit(1)
      .fixedSize()
      .frame(height: NetworkLayout.labelHeight)
  }
}
