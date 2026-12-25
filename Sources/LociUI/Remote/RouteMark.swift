import LociModel
import SwiftUI

/// The small mark of a route, without words: two ends on an amber line when direct, the same line through a thin
/// tube when through a tunnel, under a dashed arc when through the relay, and a gray line broken in the middle when
/// the Mac cannot be reached. A dot runs along the line, quicker the closer the way, and rests in the middle while
/// motion is reduced.
struct RouteMark: View {
  @Environment(\.reducesMotion) private var reduceMotion
  @Environment(\.controlActiveState) private var activeState
  @Environment(\.pageCovered) private var pageCovered
  /// `nil` when the other end cannot be reached.
  let route: Route?

  static let size = CGSize(width: 34, height: 18)

  var body: some View {
    TimelineView(
      .animation(
        minimumInterval: 1.0 / 30.0,
        paused: reduceMotion || route == nil || activeState == .inactive || pageCovered)
    ) { timeline in
      Canvas { context, _ in
        draw(in: &context, progress: route.map { RoutePulse.progress($0, at: timeline.date, reduced: reduceMotion) })
      }
    }
    .frame(width: Self.size.width, height: Self.size.height)
    .accessibilityHidden(true)
  }

  private func draw(in context: inout GraphicsContext, progress: Double?) {
    let faint = GraphicsContext.Shading.color(Palette.inkFaint)
    switch route {
    case .direct:
      let wire = Curve(from: CGPoint(x: 7, y: 9), to: CGPoint(x: 27, y: 9))
      let amber = GraphicsContext.Shading.color(Palette.Active.fill)
      context.stroke(wire.path, with: amber, style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
      ends(y: 9, in: &context, with: amber)
      if let progress { dot(at: wire.point(at: progress), in: &context, with: amber) }
    case .tunnel:
      let wire = Curve(from: CGPoint(x: 7, y: 9), to: CGPoint(x: 27, y: 9))
      let amber = GraphicsContext.Shading.color(Palette.Active.fill)
      context.stroke(wire.path, with: amber, style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
      context.stroke(
        Path(roundedRect: CGRect(x: 11.5, y: 5, width: 11, height: 8), cornerRadius: 4),
        with: .color(Palette.inkMuted), style: StrokeStyle(lineWidth: 1))
      ends(y: 9, in: &context, with: amber)
      if let progress { dot(at: wire.point(at: progress), in: &context, with: amber) }
    case .relay:
      let wire = Curve(
        from: CGPoint(x: 6, y: 13), to: CGPoint(x: 28, y: 13), through: CGPoint(x: 10, y: 3), CGPoint(x: 24, y: 3))
      context.stroke(wire.path, with: faint, style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [0.5, 3.2]))
      ends(y: 14, in: &context, with: faint)
      if let progress { dot(at: wire.point(at: progress), in: &context, with: .color(Palette.inkMuted)) }
    case nil:
      var broken = Path()
      broken.move(to: CGPoint(x: 7, y: 9))
      broken.addLine(to: CGPoint(x: 13, y: 9))
      broken.move(to: CGPoint(x: 21, y: 9))
      broken.addLine(to: CGPoint(x: 27, y: 9))
      context.stroke(
        broken, with: .color(Palette.inkFaint.opacity(0.7)), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
      ends(y: 9, in: &context, with: faint)
    }
  }

  private func ends(y: CGFloat, in context: inout GraphicsContext, with shading: GraphicsContext.Shading) {
    for x in [3.0, 31.0] { dot(at: CGPoint(x: x, y: y), radius: 2.2, in: &context, with: shading) }
  }

  private func dot(
    at point: CGPoint, radius: CGFloat = 1.7, in context: inout GraphicsContext, with shading: GraphicsContext.Shading
  ) {
    context.fill(
      Path(ellipseIn: CGRect(x: point.x - radius, y: point.y - radius, width: radius * 2, height: radius * 2)),
      with: shading)
  }
}

/// Where the dot running along a route is: once around in a period, quicker the closer the way.
enum RoutePulse {
  static func period(_ route: Route) -> TimeInterval {
    switch route {
    case .direct: 1.1
    case .tunnel: 1.6
    case .relay: 2.6
    }
  }

  /// How far along the wire, from 0 to 1; the middle while motion is reduced.
  static func progress(_ route: Route, at date: Date, reduced: Bool, offset: Double = 0) -> Double {
    guard !reduced else { return 0.5 }
    let period = period(route)
    let turns = (date.timeIntervalSinceReferenceDate + offset * period) / period
    return turns - turns.rounded(.down)
  }
}

/// A cubic Bézier wire between two points.
struct Curve: Hashable {
  let start: CGPoint
  let control1: CGPoint
  let control2: CGPoint
  let end: CGPoint

  init(from start: CGPoint, to end: CGPoint, through control1: CGPoint, _ control2: CGPoint) {
    self.start = start
    self.control1 = control1
    self.control2 = control2
    self.end = end
  }

  /// A straight wire, walked evenly.
  init(from start: CGPoint, to end: CGPoint) {
    self.init(from: start, to: end, through: start.toward(end, by: 1 / 3), start.toward(end, by: 2 / 3))
  }

  func point(at t: Double) -> CGPoint {
    let u = 1 - t
    let a = u * u * u
    let b = 3 * u * u * t
    let c = 3 * u * t * t
    let d = t * t * t
    return CGPoint(
      x: a * start.x + b * control1.x + c * control2.x + d * end.x,
      y: a * start.y + b * control1.y + c * control2.y + d * end.y)
  }

  var path: Path {
    var path = Path()
    add(to: &path)
    return path
  }

  func add(to path: inout Path) {
    path.move(to: start)
    path.addCurve(to: end, control1: control1, control2: control2)
  }
}

extension CGPoint {
  func toward(_ other: CGPoint, by fraction: Double) -> CGPoint {
    CGPoint(x: x + (other.x - x) * fraction, y: y + (other.y - y) * fraction)
  }
}
