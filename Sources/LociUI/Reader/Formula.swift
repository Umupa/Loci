import AppKit
import SwiftMath

/// A LaTeX formula set by SwiftMath and placed in the text as an image, on its own line or among words. Where
/// formulas are in the text is `FormulaText`'s to say.
enum Formula {
  /// The formula as one attachment character, or `nil` when SwiftMath cannot read it.
  static func attachment(_ latex: String, display: Bool, size: CGFloat) -> NSAttributedString? {
    var image = MathImage(
      latex: latex.trimmingCharacters(in: .whitespacesAndNewlines), fontSize: display ? size * 1.15 : size,
      textColor: Tones.ink, labelMode: display ? .display : .text, textAlignment: .left)
    let (error, rendered, layout) = image.asImage()
    guard error == nil, let rendered, let layout else { return nil }
    let attachment = NSTextAttachment()
    attachment.image = rendered
    attachment.bounds = CGRect(
      x: 0, y: -layout.descent, width: rendered.size.width, height: rendered.size.height)
    return NSAttributedString(attachment: attachment)
  }
}
