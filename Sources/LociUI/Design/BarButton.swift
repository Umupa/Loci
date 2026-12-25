import SwiftUI

/// A square icon button for a top bar or the sidebar's foot. Every such button is this one, so they are all the
/// same size, weight and shape.
struct BarButton: View {
  let symbol: String
  let title: LocalizedStringResource
  /// What it opens is open, or what it chooses is chosen.
  var on = false
  var glyphLocale: Locale?
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      BarFace(on: on) {
        Image(systemName: symbol).environment(\.locale, glyphLocale ?? .current)
      }
    }
    .buttonStyle(PressStyle())
    .help(Text(title))
    .accessibilityLabel(Text(title))
    .accessibilityAddTraits(on ? .isSelected : [])
  }
}

/// The face of a control in a top bar: a glyph, or a glyph and a few words, bare until the pointer is on it. What
/// scrolls under a bar is kept from it by `underTopBar()`, so the face needs no plate of its own.
struct BarFace<Label: View>: View {
  var on = false
  /// Room on each side of words; a lone glyph sits in a square.
  var wide = false
  @ViewBuilder let label: Label
  @Environment(\.isEnabled) private var enabled
  @State private var hovering = false

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
    label
      .font(.system(size: Self.glyph, weight: .medium))
      .foregroundStyle(on || (hovering && enabled) ? Palette.ink : Palette.inkMuted)
      .lineLimit(1)
      .padding(.horizontal, wide ? 10 : 0)
      .frame(width: wide ? nil : Size.barControl, height: Size.barControl)
      .background(shape.fill(face))
      .contentShape(shape)
      .opacity(enabled ? 1 : 0.35)
      .onHover { hovering = $0 }
  }

  /// The size of a bar's glyphs.
  static var glyph: CGFloat { 14 }

  private var face: Color {
    if on { return Palette.fillStrong }
    if hovering, enabled { return Palette.fill }
    return .clear
  }
}

extension View {
  /// Under a page's top bar, where what scrolls passes beneath the bar's buttons: the page's color, fading out
  /// toward the first line, so a button never sits on words.
  func underTopBar() -> some View {
    overlay(alignment: .top) {
      LinearGradient(
        stops: [
          .init(color: Palette.canvas, location: 0), .init(color: Palette.canvas, location: 0.6),
          .init(color: Palette.canvas.opacity(0), location: 1),
        ], startPoint: .top, endPoint: .bottom
      )
      .frame(height: Size.pageBar)
      .allowsHitTesting(false)
      .accessibilityHidden(true)
    }
  }

  /// Controls in a page's top corner, level with the window's buttons.
  func topCorner() -> some View {
    padding(.top, Size.topBarTop).padding(.trailing, Spacing.s)
  }
}

/// The page's card over the window: a hairline around it, and the window's color in its four corners. The corners
/// are drawn over the page rather than cut out of it, so a page scrolling under them is never drawn off screen.
struct PageCard: ViewModifier {
  func body(content: Content) -> some View {
    content
      .background(Palette.canvas)
      .overlay {
        ZStack {
          ForEach(Corner.allCases, id: \.self) { corner in
            CornerCover(corner: corner)
              .fill(Palette.shell)
              .frame(width: Radius.page, height: Radius.page)
              .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: corner.alignment)
          }
          RoundedRectangle(cornerRadius: Radius.page, style: .circular)
            .strokeBorder(Palette.line, lineWidth: 1)
        }
        .allowsHitTesting(false)
      }
  }
}

/// What a rounded corner leaves of its square.
private struct CornerCover: Shape {
  let corner: Corner

  func path(in rect: CGRect) -> Path {
    let left = corner.alignment.horizontal == .leading
    let top = !corner.isBottom
    let point = CGPoint(x: left ? rect.minX : rect.maxX, y: top ? rect.minY : rect.maxY)
    let center = CGPoint(x: left ? rect.maxX : rect.minX, y: top ? rect.maxY : rect.minY)
    var path = Path()
    path.move(to: point)
    path.addLine(to: CGPoint(x: center.x, y: point.y))
    path.addArc(
      center: center, radius: rect.width, startAngle: .degrees(top ? -90 : 90),
      endAngle: .degrees(left ? 180 : 0), clockwise: left == top)
    path.closeSubpath()
    return path
  }
}

extension View {
  /// Sets a page on its card.
  func pageCard() -> some View {
    modifier(PageCard())
  }
}
