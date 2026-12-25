import SwiftUI

/// Amber light running around the edge of something being worked on: a bright arc that circles once every few
/// seconds, with a soft halo behind it. Snapshots hold it still.
struct AmberGlow: ViewModifier {
  @Environment(\.reducesMotion) private var reduceMotion
  @Environment(\.controlActiveState) private var activeState
  @Environment(\.pageCovered) private var pageCovered
  let active: Bool
  let corner: CGFloat
  var width: CGFloat = 2

  private var paused: Bool {
    reduceMotion || !active || activeState == .inactive || pageCovered
  }

  func body(content: Content) -> some View {
    if active {
      TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: paused)) { context in
        let turns = reduceMotion ? 0.18 : context.date.timeIntervalSinceReferenceDate / Self.period
        let angle = Angle.degrees(turns.truncatingRemainder(dividingBy: 1) * 360)
        content
          .background { GlowHalo(corner: corner + width, angle: angle).allowsHitTesting(false) }
          .overlay {
            GlowArc(corner: corner + width, angle: angle, width: width)
              .padding(-width)
              .allowsHitTesting(false)
          }
      }
    } else {
      content
    }
  }

  /// Seconds for the arc to go once around.
  static let period = 3.4
}

/// Soft concentric amber rings painted directly without an offscreen Gaussian blur pass.
private struct GlowHalo: View {
  let corner: CGFloat
  let angle: Angle

  var body: some View {
    ZStack {
      GlowArc(corner: corner + 6, angle: angle, width: 12).opacity(0.11).padding(-7)
      GlowArc(corner: corner + 3, angle: angle, width: 7).opacity(0.18).padding(-4)
      GlowArc(corner: corner + 1, angle: angle, width: 4).opacity(0.24).padding(-2)
    }
  }
}

/// One arc of the glow's colors along a rounded rectangle's edge.
private struct GlowArc: View {
  let corner: CGFloat
  let angle: Angle
  let width: CGFloat

  var body: some View {
    RoundedRectangle(cornerRadius: corner, style: .continuous)
      .strokeBorder(
        AngularGradient(
          stops: [
            .init(color: .clear, location: 0), .init(color: .clear, location: 0.52),
            .init(color: Palette.Active.Glow.amber, location: 0.66),
            .init(color: Palette.Active.Glow.coral, location: 0.8),
            .init(color: Palette.Active.Glow.gold, location: 0.9),
            .init(color: Palette.Active.Glow.gold.opacity(0), location: 1),
          ], center: .center, angle: angle),
        lineWidth: width)
  }
}

extension View {
  /// Runs amber light around the edge while `active`.
  func amberGlow(_ active: Bool, corner: CGFloat, width: CGFloat = 2) -> some View {
    modifier(AmberGlow(active: active, corner: corner, width: width))
  }
}
