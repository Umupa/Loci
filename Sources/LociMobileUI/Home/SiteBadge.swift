import LociGlance
import SwiftUI

/// A site a panel reads, as a small circle before its title: Hacker News's own mark, or the first letter of the
/// site's name. Nothing is fetched to draw it.
struct SiteBadge: View {
  let site: String
  var size: CGFloat = 26

  var body: some View {
    face
      .frame(width: size, height: size)
      .clipShape(.circle)
      .background(Circle().fill(Ink.card).padding(-2))
      .accessibilityHidden(true)
  }

  @ViewBuilder private var face: some View {
    let name = Self.name(of: site)
    if name == "ycombinator" {
      Color(hex: 0xFF6A1F).overlay {
        Text(verbatim: "Y").font(.system(size: size * 0.54, weight: .bold)).foregroundStyle(.white)
      }
    } else {
      Circle().fill(Ink.nest).overlay {
        Text(verbatim: name.first.map { String($0).uppercased() } ?? "·")
          .font(.system(size: size * 0.5, weight: .semibold, design: .serif))
          .foregroundStyle(Ink.ink)
      }
      .overlay(Circle().strokeBorder(Ink.lineStrong, lineWidth: Metrics.hairline))
    }
  }

  /// `github` for `github.com` or `https://api.github.com/x`.
  static func name(of site: String) -> String {
    let host = URL(string: site)?.host() ?? site
    let labels = host.lowercased().split(separator: ".").map(String.init)
    return labels.count > 1 ? labels[labels.count - 2] : labels.first ?? ""
  }
}
