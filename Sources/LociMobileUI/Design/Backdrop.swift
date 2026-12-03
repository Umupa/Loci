import LociGlance
import SwiftUI

/// The paper: deepening from top to foot, with a warm light in its top left and bottom right corners and a fine
/// grain over all of it.
struct Backdrop: View {
  @Environment(\.colorScheme) private var scheme

  var body: some View {
    ZStack {
      LinearGradient(
        colors: [Ink.paper.color(in: scheme), Ink.paperDeep.color(in: scheme)], startPoint: .top, endPoint: .bottom)
      Glow(tone: Ink.glowTop, center: UnitPoint(x: 0.1, y: -0.08))
      Glow(tone: Ink.glowBottom, center: UnitPoint(x: 1.1, y: 1.08))
      GrainLayer()
    }
    .ignoresSafeArea()
  }
}

private struct Glow: View {
  @Environment(\.colorScheme) private var scheme
  let tone: Tone
  let center: UnitPoint

  var body: some View {
    Rectangle().fill(
      EllipticalGradient(
        colors: [tone.color(in: scheme), .clear], center: center, startRadiusFraction: 0, endRadiusFraction: 0.62))
  }
}
