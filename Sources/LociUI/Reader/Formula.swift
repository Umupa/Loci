import AppKit
import SwiftMath

/// A LaTeX formula set by SwiftMath and placed in the text as an image, on its own line or among words. Where
/// formulas are in the text is `FormulaText`'s to say.
@MainActor
enum Formula {
  private struct Key: Hashable {
    let latex: String
    let display: Bool
    let size: Int
    let dark: Bool
  }

  private struct Cached {
    let image: NSImage
    let bounds: CGRect
  }

  private static var cache: [Key: Cached] = [:]
  private static var order: [Key] = []
  private static let capacity = 512

  /// The formula as one attachment character, or `nil` when SwiftMath cannot read it.
  static func attachment(_ latex: String, display: Bool, size: CGFloat, dark: Bool? = nil) -> NSAttributedString? {
    let trimmed = latex.trimmingCharacters(in: .whitespacesAndNewlines)
    let isDark = dark ?? (NSAppearance.currentDrawing().bestMatch(from: [.aqua, .darkAqua]) == .darkAqua)
    let key = Key(latex: trimmed, display: display, size: Int((size * 10).rounded()), dark: isDark)
    let cached: Cached
    if let hit = cache[key] {
      cached = hit
    } else {
      let ink = resolvedInk(dark: isDark)
      var image = MathImage(
        latex: trimmed, fontSize: display ? size * 1.15 : size,
        textColor: ink, labelMode: display ? .display : .text, textAlignment: .left)
      let (error, rendered, layout) = image.asImage()
      guard error == nil, let rendered, let layout else { return nil }
      let built = Cached(
        image: rendered,
        bounds: CGRect(x: 0, y: -layout.descent, width: rendered.size.width, height: rendered.size.height))
      cache[key] = built
      order.append(key)
      if order.count > capacity {
        let evicted = order.removeFirst()
        cache.removeValue(forKey: evicted)
      }
      cached = built
    }
    let attachment = NSTextAttachment()
    attachment.image = cached.image
    attachment.bounds = cached.bounds
    return NSAttributedString(attachment: attachment)
  }

  private static func resolvedInk(dark: Bool) -> NSColor {
    var color = Tones.ink
    NSAppearance(named: dark ? .darkAqua : .aqua)?.performAsCurrentDrawingAppearance {
      color = Tones.ink.usingColorSpace(.sRGB) ?? Tones.ink
    }
    return color
  }
}
