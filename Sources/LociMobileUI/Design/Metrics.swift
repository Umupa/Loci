import LociGlance
import SwiftUI

/// The room the phone's layout is built from.
enum Metrics {
  static let gutter: CGFloat = 16
  static let gap: CGFloat = 12
  static let chrome: CGFloat = 38
  static let tabWidth: CGFloat = 56
  static let tabHeight: CGFloat = 36
  static let pillInset: CGFloat = 4
  static let panelCorner: CGFloat = 24
  static let nestCorner: CGFloat = 14
  static let cardCorner: CGFloat = 22
  static let bubbleCorner: CGFloat = 20
  /// A panel taller than this is folded until it is opened out.
  static let foldedPanel: CGFloat = 340
  /// How tall charts are drawn in a panel opened out.
  static let openChart: CGFloat = 240
  static let composer: CGFloat = 48
  /// Room below the content for the composer.
  static let bottomRoom: CGFloat = 80
  static let hairline: CGFloat = 0.5
}

extension View {
  /// The face of a panel or a card: warm glass the paper shows through, a light along its top edge, lifted off
  /// the paper by a soft shadow.
  func cardFace(corner: CGFloat = Metrics.panelCorner) -> some View {
    background(Ink.cardVeil, in: .rect(cornerRadius: corner, style: .continuous))
      .modifier(CardShadow(corner: corner))
  }

  /// The face of a card lying over other cards, as in a deck or under a finger: the same look, nothing showing
  /// through.
  func solidCardFace(corner: CGFloat = Metrics.cardCorner) -> some View {
    background(Ink.cardSolid, in: .rect(cornerRadius: corner, style: .continuous))
      .modifier(CardShadow(corner: corner))
  }

  /// The face of what sits inside a card.
  func nestFace(corner: CGFloat = Metrics.nestCorner) -> some View {
    background(Ink.nestVeil, in: .rect(cornerRadius: corner, style: .continuous))
  }
}

private struct CardShadow: ViewModifier {
  @Environment(\.colorScheme) private var scheme
  let corner: CGFloat

  func body(content: Content) -> some View {
    content
      .overlay {
        RoundedRectangle(cornerRadius: corner, style: .continuous)
          .strokeBorder(
            LinearGradient(
              stops: [
                .init(color: Ink.rim.color(in: scheme), location: 0),
                .init(color: Ink.rim.color(in: scheme).opacity(0.25), location: 0.3),
                .init(color: .clear, location: 0.7),
              ], startPoint: .top, endPoint: .bottom),
            lineWidth: Metrics.hairline
          )
          .allowsHitTesting(false)
      }
      .shadow(
        color: Ink.shadow.color(in: scheme).opacity(scheme == .dark ? 0.4 : 0.14), radius: scheme == .dark ? 16 : 14,
        y: 8)
  }
}
