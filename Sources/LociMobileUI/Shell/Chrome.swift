import SwiftUI

/// How far the screen's own bars reach in: the status bar above, the home indicator below.
struct ChromeInsets: Equatable {
  var top: CGFloat = 62
  var bottom: CGFloat = 34
  var showsFoot = false

  /// Where a page's content starts, under the top bar.
  var contentTop: CGFloat { top + Metrics.chrome + 16 }
  /// Where a page's content ends, above the home indicator or bottom status bar.
  var contentBottom: CGFloat { bottom + (showsFoot ? Metrics.bottomRoom : 24) }
}

extension EnvironmentValues {
  @Entry var chromeInsets = ChromeInsets()
}

extension View {
  /// A page that scrolls under the top bar and any status bar at the foot.
  func pageMargins(_ insets: ChromeInsets) -> some View {
    contentMargins(.top, insets.contentTop, for: .scrollContent)
      .contentMargins(.bottom, insets.contentBottom, for: .scrollContent)
      .contentMargins(.horizontal, Metrics.gutter, for: .scrollContent)
      .scrollIndicators(.hidden)
  }
}

/// The page's own paper laid back over what scrolls under the bars: solid down to the foot of the top bar, fading
/// out by where the content starts, so nothing shows through the glass at the top.
struct EdgeFades: View {
  let insets: ChromeInsets

  var body: some View {
    let solid = insets.top + Metrics.chrome + 8
    let top = insets.contentTop
    let bottom = insets.bottom + (insets.showsFoot ? Metrics.composer + 40 : 20)
    Backdrop()
      .mask {
        VStack(spacing: 0) {
          LinearGradient(
            stops: [.init(color: .black, location: solid / top), .init(color: .clear, location: 1)],
            startPoint: .top, endPoint: .bottom
          )
          .frame(height: top)
          Spacer(minLength: 0)
          LinearGradient(
            stops: [.init(color: .clear, location: 0), .init(color: .black.opacity(0.9), location: 0.75)],
            startPoint: .top, endPoint: .bottom
          )
          .frame(height: bottom)
        }
        .ignoresSafeArea()
      }
      .allowsHitTesting(false)
  }
}
