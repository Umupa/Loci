import AppKit
import Markdown

/// Setting a heading or paragraph with its translation, when there is one to show.
extension MarkdownRenderer {
  /// How close the language underneath sits to the one above: nearer than the lines of a passage are to each other,
  /// so the two read as one passage.
  static let besideGap: CGFloat = 2
  /// The second language reads as a gloss under the first: closer lines than the text it follows.
  static let besideLineSpacing: CGFloat = 6
  /// Room after a passage and its translation, wider than inside it, so each pair reads as a unit.
  static let pairSpacing: CGFloat = 26
  /// Room after a list item and its translation.
  static let itemPairSpacing: CGFloat = 14

  /// Sets `text`, the passage `markup` written out, and its translation as the mode asks: under it in the
  /// interface face, over it with the original under it a size down, or in its place in its own face. The
  /// language under the other is always the quieter one; under a heading it is a plain subtitle, not a second
  /// heading.
  func passage(
    _ text: NSAttributedString, of markup: any Markup, in setting: Setting, before: CGFloat = 0,
    after: CGFloat? = nil
  ) {
    guard let translation, translation.mode != .original,
      let translated = translation.passages[Self.source(of: markup)]
    else {
      paragraph(text, in: setting, before: before, after: after)
      return
    }
    let font = (text.length > 0 ? text.attribute(.font, at: 0, effectiveRange: nil) as? NSFont : nil) ?? body
    var under = setting
    under.marker = nil
    let pairAfter = after ?? (setting.listed ? Self.itemPairSpacing : Self.pairSpacing)
    switch translation.mode {
    case .both where translation.order == .translationAbove:
      let source = NSRange(location: tracker.originalLength, length: text.length)
      paragraph(
        inline(of: translated, font: font), in: setting, before: before, after: Self.besideGap, as: .above(source))
      paragraph(
        Self.quieted(text, body: body.pointSize, heading: Self.headingGloss), in: under, after: pairAfter,
        lineSpacing: Self.besideLineSpacing)
    case .both:
      let source = paragraph(text, in: setting, before: before, after: Self.besideGap)
      paragraph(
        Self.quieted(
          inline(of: translated, font: Self.beside(font)), body: body.pointSize,
          heading: Self.headingGloss / Self.glossScale), in: under, after: pairAfter,
        lineSpacing: Self.besideLineSpacing, as: .beside(source))
    case .translation, .original:
      let source = paragraph(text, in: setting, before: before, after: after, as: .hidden)
      paragraph(inline(of: translated, font: font), in: setting, before: before, after: after, as: .instead(source))
    }
  }

  /// The Markdown a passage is known by, as the host wrote it when it sent the passage to be translated.
  nonisolated static func source(of markup: any Markup) -> String {
    markup.detachedFromParent.format().trimmingCharacters(in: .whitespacesAndNewlines)
  }

  /// How much smaller the quieter language of a passage is set.
  static let glossScale: CGFloat = 0.88
  /// How much smaller the quieter language of a heading is set than the heading, so the title above it stays the
  /// one title.
  static let headingGloss: CGFloat = 0.62

  /// `text` a size down in the quieter color, keeping each run's face, so it reads under the language above it.
  /// Words larger than `body` are a heading's: they shrink by `heading`, but never below the gloss of body text, and
  /// lose their weight, so they read as the heading's subtitle rather than a heading of their own.
  static func quieted(_ text: NSAttributedString, body: CGFloat, heading: CGFloat) -> NSAttributedString {
    let quiet = NSMutableAttributedString(attributedString: text)
    let least = max(body * glossScale * glossScale, 13)
    quiet.enumerateAttribute(.font, in: quiet.fullRange) { value, range, _ in
      guard let font = value as? NSFont else { return }
      let headed = font.pointSize > body
      let size = max(font.pointSize * (headed ? heading : glossScale), least)
      quiet.addAttribute(.font, value: headed ? regular(font, size: size) : font.withSize(size), range: range)
    }
    quiet.addAttribute(.foregroundColor, value: Tones.inkMuted, range: quiet.fullRange)
    return quiet
  }

  /// `font` at `size` and the regular weight.
  private static func regular(_ font: NSFont, size: CGFloat) -> NSFont {
    let descriptor = font.fontDescriptor.withSymbolicTraits(font.fontDescriptor.symbolicTraits.subtracting(.bold))
      .addingAttributes([.traits: [NSFontDescriptor.TraitKey.weight: NSFont.Weight.regular.rawValue]])
    return NSFont(descriptor: descriptor, size: size) ?? font.withSize(size)
  }

  /// The interface face a little smaller than `font`, keeping whether it is bold.
  static func beside(_ font: NSFont) -> NSFont {
    let bold = font.fontDescriptor.symbolicTraits.contains(.bold)
    return NSFont.systemFont(ofSize: max(font.pointSize * glossScale, 13), weight: bold ? .semibold : .regular)
  }

  /// The words of a translated heading or paragraph, set like the original's.
  private func inline(of markdown: String, font: NSFont) -> NSAttributedString {
    var node: (any Markup)? = Document(parsing: markdown).child(at: 0)
    while let current = node, !(current is Paragraph || current is Heading) { node = current.child(at: 0) }
    guard let node else { return NSAttributedString(string: markdown, attributes: attributes(font: font)) }
    return inline(node.children, font: font)
  }
}
