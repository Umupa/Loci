import LociGlance
import SwiftUI

/// The paper with a warm light in its top left and bottom right corners.
struct Backdrop: View {
  var body: some View {
    ZStack {
      Rectangle().fill(Ink.paper)
      Glow(tone: Ink.glowTop, center: UnitPoint(x: 0.1, y: -0.08))
      Glow(tone: Ink.glowBottom, center: UnitPoint(x: 1.1, y: 1.08))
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
