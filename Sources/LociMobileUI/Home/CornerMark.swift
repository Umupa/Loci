import LociGlance
import SwiftUI

/// The mark at a panel's top right: two corners pointing out, ⌝ and ⌞, while the panel is folded. As it opens
/// out each corner turns half a turn on its way to the middle, so the opened panel's mark points in.
struct CornerMark: Shape {
  /// 0 folded, 1 opened out.
  var progress: CGFloat

  var animatableData: CGFloat {
    get { progress }
    set { progress = newValue }
  }

  func path(in rect: CGRect) -> Path {
    let side = min(rect.width, rect.height)
    let arm = side * 0.34
    let gap = side * 0.2
    let center = CGPoint(x: rect.midX, y: rect.midY)
    let out = CGPoint(x: side / 2, y: -side / 2)
    let into = CGPoint(x: gap, y: -gap)
    let turn = CGFloat.pi * progress
    var path = Path()
    for mirror in [CGFloat(1), -1] {
      let corner = CGPoint(
        x: center.x + mirror * (out.x + (into.x - out.x) * progress),
        y: center.y + mirror * (out.y + (into.y - out.y) * progress))
      let along = CGPoint(x: -cos(turn) * arm * mirror, y: -sin(turn) * arm * mirror)
      let down = CGPoint(x: sin(turn) * arm * mirror, y: cos(turn) * arm * mirror)
      path.move(to: CGPoint(x: corner.x + along.x, y: corner.y + along.y))
      path.addLine(to: corner)
      path.addLine(to: CGPoint(x: corner.x + down.x, y: corner.y + down.y))
    }
    return path
  }
}
