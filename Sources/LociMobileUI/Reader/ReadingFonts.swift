import LociGlance
import SwiftUI

#if canImport(UIKit)
  import UIKit
  typealias PlatformFont = UIFont
  typealias PlatformColor = UIColor
  typealias PlatformImage = UIImage
#else
  import AppKit
  typealias PlatformFont = NSFont
  typealias PlatformColor = NSColor
  typealias PlatformImage = NSImage
#endif

/// The phone's reading type: the serif for articles, at the size the reader chose, headings growing with it.
enum ReadingFonts {
  static let paragraphSpacing: CGFloat = 16
  static let itemSpacing: CGFloat = 4
  static let listIndent: CGFloat = 22
  static let quoteIndent: CGFloat = 16
  static let codePadding: CGFloat = 12
  static let columnGap: CGFloat = 20

  static func body(serif: Bool, look: ReadingLook) -> PlatformFont {
    let size = CGFloat(look.size)
    return serif ? serifFont(size, bold: false) : .systemFont(ofSize: size)
  }

  static func heading(_ level: Int, serif: Bool, look: ReadingLook) -> PlatformFont {
    let standard: CGFloat =
      switch level {
      case 1: 28
      case 2: 23
      case 3: 20
      default: 18
      }
    let size = (standard * look.scale).rounded()
    return serif && level <= 2 ? serifFont(size, bold: true) : .systemFont(ofSize: size, weight: .semibold)
  }

  static func headingSpacing(_ level: Int) -> (before: CGFloat, after: CGFloat) {
    level <= 2 ? (28, 12) : (20, 8)
  }

  static var code: PlatformFont { .monospacedSystemFont(ofSize: 13, weight: .regular) }

  static func inlineCode(beside font: PlatformFont) -> PlatformFont {
    .monospacedSystemFont(ofSize: font.pointSize - 2, weight: .regular)
  }

  static func bold(_ font: PlatformFont) -> PlatformFont { styled(font, bold: true) }

  static func italic(_ font: PlatformFont) -> PlatformFont { styled(font, bold: false) }

  private static func serifFont(_ size: CGFloat, bold: Bool) -> PlatformFont {
    let base = PlatformFont.systemFont(ofSize: size, weight: bold ? .semibold : .regular)
    #if canImport(UIKit)
      return base.fontDescriptor.withDesign(.serif).map { UIFont(descriptor: $0, size: size) } ?? base
    #else
      return base.fontDescriptor.withDesign(.serif).flatMap { NSFont(descriptor: $0, size: size) } ?? base
    #endif
  }

  private static func styled(_ font: PlatformFont, bold: Bool) -> PlatformFont {
    #if canImport(UIKit)
      let trait: UIFontDescriptor.SymbolicTraits = bold ? .traitBold : .traitItalic
      return font.fontDescriptor.withSymbolicTraits(font.fontDescriptor.symbolicTraits.union(trait))
        .map { UIFont(descriptor: $0, size: font.pointSize) } ?? font
    #else
      let trait: NSFontDescriptor.SymbolicTraits = bold ? .bold : .italic
      return NSFont(
        descriptor: font.fontDescriptor.withSymbolicTraits(font.fontDescriptor.symbolicTraits.union(trait)),
        size: font.pointSize) ?? font
    #endif
  }
}

extension Tone {
  /// The tone for a text view, changing with the view's own appearance.
  var platform: PlatformColor {
    #if canImport(UIKit)
      UIColor { traits in UIColor(traits.userInterfaceStyle == .dark ? dark : light) }
    #else
      NSColor(name: nil) { appearance in
        NSColor(appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light)
      }
    #endif
  }
}
