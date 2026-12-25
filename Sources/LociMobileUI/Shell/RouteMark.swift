import LociModel
import SwiftUI

/// The small mark of a route, without words, as on the Mac: two ends on an amber line when direct, the same line
/// through a thin tube when through a tunnel, under a dashed arc when through the relay, and a gray line broken in
/// the middle when the Mac cannot be reached. A dot runs along the line, quicker the closer the way, and rests in
/// the middle while motion is reduced.
struct RouteMark: View {
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.scenePhase) private var scenePhase
  /// `nil` when the Mac cannot be reached.
  let route: Route?

  var body: some View {
    TimelineView(
      .animation(
        minimumInterval: 1.0 / 30.0,
        paused: reduceMotion || route == nil || scenePhase != .active)
    ) { timeline in
      Canvas { context, _ in
        let progress = route.map { RoutePulse.progress($0, at: timeline.date, reduced: reduceMotion) }
        switch route {
        case .direct:
          let wire = Wire(from: CGPoint(x: 7, y: 9), to: CGPoint(x: 27, y: 9))
          context.stroke(wire.path, with: .style(Ink.accent), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
          Self.ends(y: 9, in: context, with: .style(Ink.accent))
          if let progress { Self.dot(at: wire.point(at: progress), radius: 1.7, in: context, with: .style(Ink.accent)) }
        case .tunnel:
          let wire = Wire(from: CGPoint(x: 7, y: 9), to: CGPoint(x: 27, y: 9))
          context.stroke(wire.path, with: .style(Ink.accent), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
          context.stroke(
            Path(roundedRect: CGRect(x: 11.5, y: 5, width: 11, height: 8), cornerRadius: 4), with: .style(Ink.inkMuted),
            style: StrokeStyle(lineWidth: 1))
          Self.ends(y: 9, in: context, with: .style(Ink.accent))
          if let progress { Self.dot(at: wire.point(at: progress), radius: 1.7, in: context, with: .style(Ink.accent)) }
        case .relay:
          let wire = Wire(
            from: CGPoint(x: 6, y: 13), to: CGPoint(x: 28, y: 13), through: CGPoint(x: 10, y: 3), CGPoint(x: 24, y: 3))
          context.stroke(
            wire.path, with: .style(Ink.inkFaint), style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [0.5, 3.2]))
          Self.ends(y: 14, in: context, with: .style(Ink.inkFaint))
          if let progress {
            Self.dot(at: wire.point(at: progress), radius: 1.7, in: context, with: .style(Ink.inkMuted))
          }
        case nil:
          var broken = Path()
          broken.move(to: CGPoint(x: 7, y: 9))
          broken.addLine(to: CGPoint(x: 13, y: 9))
          broken.move(to: CGPoint(x: 21, y: 9))
          broken.addLine(to: CGPoint(x: 27, y: 9))
          context.stroke(broken, with: .style(Ink.inkFaint), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
          Self.ends(y: 9, in: context, with: .style(Ink.inkFaint))
        }
      }
    }
    .frame(width: 34, height: 18)
    .accessibilityHidden(true)
  }

  private static func ends(y: CGFloat, in context: GraphicsContext, with shading: GraphicsContext.Shading) {
    for x in [3.0, 31.0] { dot(at: CGPoint(x: x, y: y), radius: 2.2, in: context, with: shading) }
  }

  static func dot(
    at point: CGPoint, radius: CGFloat, in context: GraphicsContext, with shading: GraphicsContext.Shading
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
  static func progress(_ route: Route, at date: Date, reduced: Bool) -> Double {
    guard !reduced else { return 0.5 }
    let turns = date.timeIntervalSinceReferenceDate / period(route)
    return turns - turns.rounded(.down)
  }
}

/// A cubic Bézier wire between two points.
struct Wire: Hashable {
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
    let third = CGPoint(x: (end.x - start.x) / 3, y: (end.y - start.y) / 3)
    self.init(
      from: start, to: end, through: CGPoint(x: start.x + third.x, y: start.y + third.y),
      CGPoint(x: start.x + third.x * 2, y: start.y + third.y * 2))
  }

  func point(at t: Double) -> CGPoint {
    let u = 1 - t
    let (a, b, c, d) = (u * u * u, 3 * u * u * t, 3 * u * t * t, t * t * t)
    return CGPoint(
      x: a * start.x + b * control1.x + c * control2.x + d * end.x,
      y: a * start.y + b * control1.y + c * control2.y + d * end.y)
  }

  var path: Path {
    var path = Path()
    path.move(to: start)
    path.addCurve(to: end, control1: control1, control2: control2)
    return path
  }
}
