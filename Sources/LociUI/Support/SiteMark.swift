import Foundation
import SwiftUI

/// How a site is marked before its title: Hacker News's own mark, or a seal with the first letter of the name.
enum SiteMark: Equatable {
  case hackerNews
  case letter(Character)

  /// From a domain such as `news.ycombinator.com` or a whole address.
  init(_ site: String) {
    let host = URL(string: site)?.host() ?? site
    let labels = host.lowercased().split(separator: ".").map(String.init)
    if labels.suffix(2).joined(separator: ".") == "ycombinator.com" {
      self = .hackerNews
      return
    }
    let name = labels.count > 1 ? labels[labels.count - 2] : labels.first
    self = .letter(name?.first.map { Character($0.uppercased()) } ?? "·")
  }
}

/// A site's mark in a small circle, ringed in the color of what it sits on so marks side by side stay apart.
struct SiteBadge: View {
  let site: String
  var size = Size.siteMark
  var ring = Palette.surface

  var body: some View {
    face
      .frame(width: size, height: size)
      .background(Circle().fill(Palette.paper))
      .clipShape(Circle())
      .background(Circle().fill(ring).padding(-2))
      .accessibilityHidden(true)
  }

  @ViewBuilder private var face: some View {
    switch SiteMark(site) {
    case .hackerNews:
      Palette.Site.hackerNews.overlay {
        Text(verbatim: "Y").font(.system(size: size / 2, weight: .bold)).foregroundStyle(Palette.Site.mark)
      }
    case .letter(let first): SiteSeal(letter: String(first), side: size)
    }
  }
}

/// A site's first letter in serif ink inside a thin ring, on paper: how the cover of an item without a picture
/// and a site the app has no mark for are marked.
struct SiteSeal<Face: View>: View {
  let side: CGFloat
  @ViewBuilder let face: Face

  var body: some View {
    face
      .foregroundStyle(Palette.paperInk)
      .frame(width: side, height: side)
      .overlay(Circle().strokeBorder(Palette.paperInk.opacity(0.7), lineWidth: max(side * 0.025, 1)))
  }
}

extension SiteSeal where Face == Text {
  init(letter: String, side: CGFloat) {
    self.init(side: side) { Text(serif: letter.uppercased(), Serif.Face(size: side * 0.46, weight: .medium)) }
  }

  /// The first letter or digit in `text`, falling back to its first non-whitespace character.
  static func letter(for text: String) -> String {
    let meaningful = text.first { $0.isLetter || $0.isNumber }
    guard let chosen = meaningful ?? text.first(where: { !$0.isWhitespace }) else { return "" }
    return String(chosen).uppercased()
  }
}
