import SwiftUI

/// A soft shadow under a shape, drawn as a few faint copies of the shape, each a little larger, rather than with
/// `shadow(_:)`. A shadow filter is a blur of everything it covers, done away from the screen on every frame;
/// a gallery of covers with one each, under glass buttons and a floating dock, is redrawn through a dozen blurs
/// each time, and drawing the window without the graphics card, as a snapshot does, takes seconds.
struct SoftShadow<S: InsettableShape>: View {
  let shape: S
  var color = Color.black
  /// How dark it is under the shape itself.
  let opacity: Double
  /// How far past the shape's edge it fades out.
  let radius: CGFloat
  var y: CGFloat = 0

  var steps = 8

  var body: some View {
    ZStack {
      ForEach(1...steps, id: \.self) { step in
        shape.inset(by: -radius * CGFloat(step) / CGFloat(steps))
          .fill(color.opacity(opacity / Double(steps)))
      }
    }
    .offset(y: y)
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
