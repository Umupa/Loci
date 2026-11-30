import LociGlance
import SwiftUI

/// The room the phone's layout is built from.
enum Metrics {
  static let gutter: CGFloat = 16
  static let gap: CGFloat = 14
  static let chrome: CGFloat = 48
  static let tabWidth: CGFloat = 64
  static let tabHeight: CGFloat = 44
  static let pillInset: CGFloat = 4
  static let panelCorner: CGFloat = 30
  static let nestCorner: CGFloat = 18
  static let cardCorner: CGFloat = 28
  static let bubbleCorner: CGFloat = 26
  /// A panel taller than this is folded until it is opened out.
  static let foldedPanel: CGFloat = 440
  static let composer: CGFloat = 58
  /// Room below the content for the composer.
  static let bottomRoom: CGFloat = 96
  static let hairline: CGFloat = 0.5
}

extension View {
  /// The face of a panel or a card: rounded, lifted off the paper by a warm shadow.
  func cardFace(corner: CGFloat = Metrics.panelCorner) -> some View {
    background(Ink.card, in: .rect(cornerRadius: corner, style: .continuous))
      .modifier(CardShadow(corner: corner))
  }

  /// The face of what sits inside a card.
  func nestFace(corner: CGFloat = Metrics.nestCorner) -> some View {
    background(Ink.nest, in: .rect(cornerRadius: corner, style: .continuous))
  }
}

private struct CardShadow: ViewModifier {
  @Environment(\.colorScheme) private var scheme
  let corner: CGFloat

  func body(content: Content) -> some View {
    content
      .overlay {
        if scheme == .dark {
          RoundedRectangle(cornerRadius: corner, style: .continuous)
            .strokeBorder(Color(hex: 0xFFF5E6, opacity: 0.04), lineWidth: Metrics.hairline)
        }
      }
      .shadow(color: Ink.shadow.color(in: scheme).opacity(scheme == .dark ? 0.55 : 0.22), radius: 18, y: 10)
  }
}
