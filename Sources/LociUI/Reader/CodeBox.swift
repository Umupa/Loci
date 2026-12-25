import AppKit
import Markdown

/// Setting a code block in its box, and a prose block's translation in a box of its own right beside it.
extension MarkdownRenderer {
  /// How far apart the two boxes of a translated prose block stand: close enough to read as one block.
  static let boxGap: CGFloat = 6

  /// Sets `code` in a box. When `markup` is a prose block with a translation to show, the translation gets the same
  /// box, over, under or in place of the original as the mode asks; the box underneath is the quieter one. Only the
  /// original is colored as code, and each box copies its own text.
  mutating func codeBlock(_ code: String, language: String?, of markup: (any Markup)?, in setting: Setting) {
    guard let markup, let translation, translation.mode != .original,
      let translated = translation.passages[Self.source(of: markup)].map(Self.blockText)
    else {
      place(box(code, language: language, in: setting), code: code, language: language, colored: true)
      return
    }
    let pairAfter = ReadingStyle.codePadding + Self.boxGap
    switch translation.mode {
    case .both where translation.order == .translationAbove:
      let original = box(code, language: language, in: setting, quiet: true)
      let source = NSRange(location: tracker.originalLength, length: max(original.length - 1, 0))
      place(
        box(translated, language: nil, in: setting, after: pairAfter), code: translated, language: nil,
        colored: false, as: .above(source))
      place(original, code: code, language: language, colored: false)
    case .both:
      let source = place(
        box(code, language: language, in: setting, after: pairAfter), code: code, language: language, colored: true)
      place(
        box(translated, language: nil, in: setting, quiet: true), code: translated, language: nil, colored: false,
        as: .beside(source))
    case .translation, .original:
      let source = place(box(code, language: language, in: setting), code: code, language: language, as: .hidden)
      place(
        box(translated, language: nil, in: setting), code: translated, language: nil, colored: false,
        as: .instead(source))
    }
  }

  /// The words of a translated prose block, whether or not the model kept its fences.
  nonisolated static func blockText(_ translated: String) -> String {
    let document = Document(parsing: translated)
    if document.childCount == 1, let block = document.child(at: 0) as? CodeBlock { return block.code }
    return translated.trimmingCharacters(in: .whitespacesAndNewlines)
  }

  /// Adds a box as `part` and, when it shows, remembers it for its copy button; returns where it is in the original.
  @discardableResult private mutating func place(
    _ text: NSAttributedString, code: String, language: String?, colored: Bool = false,
    as part: TranslationMap.Part = .original
  ) -> NSRange {
    guard text.length > 0 else { return NSRange(location: tracker.originalLength, length: 0) }
    let start = output.length
    let source = tracker.add(text, as: part, to: output)
    guard output.length > start else { return source }
    codeBlocks.append(
      ReaderCodeBlock(language: language, code: code, range: NSRange(location: start, length: output.length - start)))
    guard colored else { return source }
    for (range, color) in CodeColors.colors(of: code, language: language) {
      let shifted = NSRange(location: start + range.location, length: range.length)
      guard NSMaxRange(shifted) <= output.length else { continue }
      output.addAttribute(.foregroundColor, value: color, range: shifted)
    }
    return source
  }

  /// Each line of `code` as a paragraph of one box, in the code face. `after` is the room under the box.
  private func box(
    _ code: String, language: String?, in setting: Setting, quiet: Bool = false, after: CGFloat? = nil
  ) -> NSAttributedString {
    var lines = code.split(separator: "\n", omittingEmptySubsequences: false)
    if lines.last?.isEmpty == true { lines.removeLast() }
    let text = NSMutableAttributedString()
    for (index, line) in lines.enumerated() {
      let decoration = BlockDecoration.code(line: index, of: lines.count)
      let paragraphStyle = style(in: setting, spacing: 0, lineSpacing: 3)
      paragraphStyle.firstLineHeadIndent = setting.indent + ReadingStyle.codePadding
      paragraphStyle.headIndent = setting.indent + ReadingStyle.codePadding
      paragraphStyle.tailIndent = -ReadingStyle.codePadding
      paragraphStyle.lineBreakMode = .byWordWrapping
      if decoration == .codeFirst || decoration == .codeOnly {
        paragraphStyle.paragraphSpacingBefore = ReadingStyle.codePadding
      }
      if decoration == .codeLast || decoration == .codeOnly {
        paragraphStyle.paragraphSpacing = after ?? ReadingStyle.paragraphSpacing + ReadingStyle.codePadding
      }
      var lineAttributes = attributes(font: ReadingStyle.code, style: paragraphStyle, decoration: decoration)
      if quiet { lineAttributes[.foregroundColor] = Tones.inkMuted }
      if decoration == .codeFirst || decoration == .codeOnly, let language, !language.isEmpty {
        lineAttributes[.codeLanguage] = language
        paragraphStyle.tailIndent = -ReadingStyle.codePadding - BlockFragment.badgeRoom(for: language)
      }
      text.append(NSAttributedString(string: line + "\n", attributes: lineAttributes))
    }
    return text
  }
}
