import AppKit
import Markdown

/// Sets Markdown as it is typed: headings, bold, slanted, struck, code, links and quotes take their look, and the
/// marks that make them stay where they are, fainter.
@MainActor
enum MarkdownTyping {
  /// The look of text with no Markdown in it.
  static func plain(size: CGFloat) -> [NSAttributedString.Key: Any] {
    [.font: NSFont.systemFont(ofSize: size), .foregroundColor: Tones.ink]
  }

  /// Sets all of `text` again from what is written in it now.
  static func style(_ text: NSMutableAttributedString, size: CGFloat) {
    let whole = NSRange(location: 0, length: text.length)
    text.beginEditing()
    text.setAttributes(plain(size: size), range: whole)
    var walker = Walker(text: text, size: size, lines: Lines(text.string))
    walker.visit(Document(parsing: text.string, options: [.disableSmartOpts]))
    text.endEditing()
  }

  private struct Walker: MarkupWalker {
    let text: NSMutableAttributedString
    let size: CGFloat
    let lines: Lines

    mutating func visitHeading(_ heading: Heading) {
      guard let whole = range(of: heading) else { return }
      let grown = size + CGFloat(max(4 - heading.level, 0)) * 1.5
      text.enumerateAttribute(.font, in: whole) { value, part, _ in
        guard let font = value as? NSFont else { return }
        let resized = NSFontManager.shared.convert(font, toSize: grown)
        text.addAttribute(.font, value: NSFontManager.shared.convert(resized, toHaveTrait: .boldFontMask), range: part)
      }
      fainter(markOf: heading, in: whole)
      descendInto(heading)
    }

    mutating func visitStrong(_ strong: Strong) {
      trait(.boldFontMask, of: strong)
      descendInto(strong)
    }

    mutating func visitEmphasis(_ emphasis: Emphasis) {
      trait(.italicFontMask, of: emphasis)
      descendInto(emphasis)
    }

    mutating func visitStrikethrough(_ strikethrough: Strikethrough) {
      guard let whole = range(of: strikethrough) else { return }
      text.addAttribute(.strikethroughStyle, value: NSUnderlineStyle.single.rawValue, range: whole)
      fainter(marksAround: strikethrough, in: whole)
      descendInto(strikethrough)
    }

    mutating func visitLink(_ link: Link) {
      guard let whole = range(of: link) else { return }
      text.addAttribute(.foregroundColor, value: Tones.accentInk, range: whole)
      fainter(marksAround: link, in: whole)
      descendInto(link)
    }

    mutating func visitInlineCode(_ code: InlineCode) {
      guard let whole = range(of: code) else { return }
      monospaced(whole)
      let mark = max((whole.length - (code.code as NSString).length) / 2, 0)
      faint(NSRange(location: whole.location, length: mark))
      faint(NSRange(location: NSMaxRange(whole) - mark, length: mark))
    }

    mutating func visitCodeBlock(_ code: CodeBlock) {
      guard let whole = range(of: code) else { return }
      monospaced(whole)
    }

    mutating func visitListItem(_ item: ListItem) {
      if let whole = range(of: item) { fainter(markOf: item, in: whole) }
      descendInto(item)
    }

    mutating func visitBlockQuote(_ quote: BlockQuote) {
      if let whole = range(of: quote) { text.addAttribute(.foregroundColor, value: Tones.inkMuted, range: whole) }
      descendInto(quote)
    }

    private func trait(_ trait: NSFontTraitMask, of markup: any Markup) {
      guard let whole = range(of: markup) else { return }
      text.enumerateAttribute(.font, in: whole) { value, part, _ in
        guard let font = value as? NSFont else { return }
        text.addAttribute(.font, value: NSFontManager.shared.convert(font, toHaveTrait: trait), range: part)
      }
      fainter(marksAround: markup, in: whole)
    }

    private func monospaced(_ range: NSRange) {
      text.addAttribute(.font, value: NSFont.monospacedSystemFont(ofSize: size * 0.92, weight: .regular), range: range)
    }

    /// What comes before `markup`'s first child: a heading's hashes, a list item's dash or number.
    private func fainter(markOf markup: any Markup, in whole: NSRange) {
      guard let first = markup.child(at: 0).flatMap(range(of:)) else { return faint(whole) }
      faint(NSRange(location: whole.location, length: first.location - whole.location))
    }

    /// What comes before `markup`'s first child and after its last: stars, tildes, brackets and the address.
    private func fainter(marksAround markup: any Markup, in whole: NSRange) {
      guard let first = markup.child(at: 0).flatMap(range(of:)),
        let last = markup.child(at: markup.childCount - 1).flatMap(range(of:))
      else { return faint(whole) }
      faint(NSRange(location: whole.location, length: first.location - whole.location))
      faint(NSRange(location: NSMaxRange(last), length: NSMaxRange(whole) - NSMaxRange(last)))
    }

    private func faint(_ range: NSRange) {
      guard range.length > 0 else { return }
      text.addAttribute(.foregroundColor, value: Tones.inkFaint, range: range)
    }

    private func range(of markup: any Markup) -> NSRange? {
      markup.range.flatMap(lines.range)
    }
  }

  /// Where each line of a text starts, to find what a Markdown source range covers.
  private struct Lines {
    let string: String
    let starts: [String.Index]
    let utf16Starts: [Int]
    let utf16Total: Int

    init(_ string: String) {
      self.string = string
      var starts = [string.startIndex]
      var utf16Starts = [0]
      let utf16 = string.utf16
      var index = string.startIndex
      var offset = 0
      while let newline = string[index...].firstIndex(of: "\n") {
        let next = string.index(after: newline)
        offset += utf16.distance(from: index, to: next)
        index = next
        starts.append(index)
        utf16Starts.append(offset)
      }
      offset += utf16.distance(from: index, to: string.endIndex)
      self.starts = starts
      self.utf16Starts = utf16Starts
      utf16Total = offset
    }

    func range(_ source: SourceRange) -> NSRange? {
      guard let lower = utf16Offset(source.lowerBound), let upper = utf16Offset(source.upperBound), lower <= upper
      else {
        return nil
      }
      return NSRange(location: lower, length: upper - lower)
    }

    /// Lines and columns count from one, columns in UTF-8 bytes.
    private func utf16Offset(_ location: SourceLocation) -> Int? {
      guard location.line >= 1 else { return nil }
      guard location.line <= starts.count else { return utf16Total }
      let lineIndex = location.line - 1
      let start = starts[lineIndex]
      let offset = location.column - 1
      guard offset >= 0 else { return utf16Total }
      let utf8 = string.utf8
      guard let target = utf8.index(start, offsetBy: offset, limitedBy: utf8.endIndex),
        let aligned = target.samePosition(in: string)
      else { return utf16Total }
      return utf16Starts[lineIndex] + string.utf16.distance(from: start, to: aligned)
    }
  }
}
