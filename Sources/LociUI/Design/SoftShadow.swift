import Foundation
import SwiftUI

/// A soft warm shadow under a shape. Normal rendering uses a natural two-layer contact and ambient shadow;
/// snapshot rendering uses a finely stepped falloff with tightened offset so Core Animation performs no
/// off-screen blur passes while avoiding visible banding or spilling onto views below.
struct SoftShadow<S: InsettableShape>: View {
  @Environment(\.suppressMotion) private var suppressMotion
  @Environment(\.colorScheme) private var scheme
  let shape: S
  var color = Color.black
  /// How dark it is under the shape itself.
  let opacity: Double
  /// How far past the shape's edge it fades out.
  let radius: CGFloat
  var y: CGFloat = 0

  var steps = 8

  var body: some View {
    if suppressMotion {
      steppedShadow
    } else {
      shape
        .fill(Palette.menuFace)
        .shadow(color: tint.opacity(opacity * 0.4), radius: max(radius * 0.14, 1.5), y: max(y * 0.15, 1))
        .shadow(color: tint.opacity(opacity * 0.65), radius: radius * 0.6, y: y * 0.5)
        .allowsHitTesting(false)
    }
  }

  private var tint: Color {
    scheme == .light ? Palette.warmShadow : color
  }

  private var steppedShadow: some View {
    let layers = radius <= 4 ? max(steps, 4) : max(steps * 3, 20)
    let spread = min(radius * 0.55, 22)
    let lift = min(y * 0.45, 11)
    let totalOpacity = opacity * (scheme == .light ? 0.52 : 0.72)
    let weights = (1...layers).map { step -> Double in
      let progress = (Double(step) - 0.5) / Double(layers)
      return pow(1 - progress, 1.85)
    }
    let weightSum = weights.reduce(0, +)
    return ZStack {
      ForEach(0..<layers, id: \.self) { index in
        shape.inset(by: -spread * CGFloat(index + 1) / CGFloat(layers))
          .fill(tint.opacity(totalOpacity * weights[index] / weightSum))
      }
    }
    .offset(y: lift)
    .allowsHitTesting(false)
  }
}

extension View {
  /// A card's soft shadow in light; in dark, where shadows vanish, a faint hairline instead.
  func cardShadow<S: InsettableShape>(_ shape: S) -> some View {
    modifier(CardShadow(shape: shape))
  }
}

private struct CardShadow<S: InsettableShape>: ViewModifier {
  let shape: S
  @Environment(\.colorScheme) private var scheme

  func body(content: Content) -> some View {
    if scheme == .dark {
      content.overlay(shape.strokeBorder(Palette.cardEdge, lineWidth: Size.hairline))
    } else {
      content
        .shadow(color: .black.opacity(0.04), radius: 0, y: 0.5)
        .shadow(color: Palette.warmShadow.opacity(0.08), radius: 1.5, y: 1)
    }
  }
}
