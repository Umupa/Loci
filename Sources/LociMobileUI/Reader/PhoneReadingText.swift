import Foundation
import LociGlance
import LociReaderKit
import Markdown
import SwiftMath

#if canImport(UIKit)
  import UIKit
#else
  import AppKit
#endif

/// An item's Markdown, set for reading on the phone. Its characters are the ones the Mac's reader reads from, so
/// a highlight made on either is found on the other by its words: paragraphs end in a line break, list items open
/// with their marker and a tab, a table is its rows of cells between tabs, and a picture or a formula is one
/// attachment character.
struct PhoneReadingText {
  let string: NSAttributedString

  /// Pictures named in `images` by their address stand on lines of their own, no wider than `column`; the rest
  /// show their description. An article reads in the serif, in the size and spacing of `look`. Formulas are drawn
  /// in the ink of `dark` or light.
  init(
    markdown: String, images: [String: PlatformImage] = [:], serif: Bool = true, dark: Bool = false,
    column: CGFloat = 340, look: ReadingLook = .standard
  ) {
    var renderer = PhoneMarkdown(images: images, serif: serif, dark: dark, column: column, look: look)
    renderer.render(Document(parsing: markdown))
    string = renderer.finished()
  }

  var plain: String { string.string }
}

/// Walks a Markdown document and appends each block as one or more paragraphs.
private struct PhoneMarkdown {
  let images: [String: PlatformImage]
  let serif: Bool
  let dark: Bool
  let column: CGFloat
  let look: ReadingLook
  let output = NSMutableAttributedString()

  var body: PlatformFont { ReadingFonts.body(serif: serif, look: look) }

  struct Setting {
    var indent: CGFloat = 0
    var quoted = false
    var marker: String?
    var listed = false
    /// Where the rule of the quote the words are in stands.
    var quoteRule: CGFloat?
  }

  init(images: [String: PlatformImage], serif: Bool, dark: Bool, column: CGFloat, look: ReadingLook) {
    self.images = images
    self.serif = serif
    self.dark = dark
    self.column = column
    self.look = look
  }

  mutating func render(_ document: Document) {
    for child in document.children { block(child, in: Setting()) }
  }

  func finished() -> NSAttributedString {
    if output.string.hasSuffix("\n") { output.deleteCharacters(in: NSRange(location: output.length - 1, length: 1)) }
    return output
  }

  private mutating func block(_ markup: any Markup, in setting: Setting) {
    switch markup {
    case let heading as Heading:
      let spacing = ReadingFonts.headingSpacing(heading.level)
      paragraph(
        inline(heading.children, font: ReadingFonts.heading(heading.level, serif: serif, look: look)), in: setting,
        before: output.length == 0 ? 0 : spacing.before, after: spacing.after)
    case let paragraph as Paragraph:
      if paragraph.childCount == 1, let picture = paragraph.child(at: 0) as? Markdown.Image,
        let source = picture.source, let image = images[source]
      {
        figure(image, in: setting)
        return
      }
      if let latex = FormulaText.display(in: paragraph.plainText), formulaBlock(latex, in: setting) { return }
      self.paragraph(inline(paragraph.children, font: body), in: setting)
    case let code as CodeBlock:
      if let language = code.language?.lowercased(), FormulaText.blockLanguages.contains(language),
        formulaBlock(code.code, in: setting)
      {
        return
      }
      codeBlock(code.code, language: code.language, in: setting)
    case let html as HTMLBlock:
      codeBlock(html.rawHTML, language: "html", in: setting)
    case let list as UnorderedList:
      for item in list.listItems { listItem(item, marker: "•", in: setting) }
    case let list as OrderedList:
      for (index, item) in list.listItems.enumerated() {
        listItem(item, marker: "\(Int(list.startIndex) + index).", in: setting)
      }
    case let quote as BlockQuote:
      var inside = setting
      inside.quoteRule = setting.indent + 1
      inside.indent += ReadingFonts.quoteIndent
      inside.quoted = true
      for child in quote.children { block(child, in: inside) }
      endQuote()
    case is ThematicBreak:
      let paragraphStyle = style(in: setting)
      paragraphStyle.paragraphSpacingBefore = ReadingFonts.paragraphSpacing / 2
      var breakAttributes = attributes(font: body, style: paragraphStyle)
      breakAttributes[ReadingRule.sectionBreak] = true
      output.append(NSAttributedString(string: "\n", attributes: breakAttributes))
    case let table as Markdown.Table:
      self.table(table, in: setting)
    default:
      for child in markup.children { block(child, in: setting) }
    }
  }

  private mutating func listItem(_ item: ListItem, marker: String, in setting: Setting) {
    var inside = setting
    inside.indent += ReadingFonts.listIndent
    inside.listed = true
    switch item.checkbox {
    case .checked: inside.marker = "☑"
    case .unchecked: inside.marker = "☐"
    case nil: inside.marker = marker
    }
    for child in item.children {
      block(child, in: inside)
      inside.marker = nil
    }
  }

  private func paragraph(_ text: NSAttributedString, in setting: Setting, before: CGFloat = 0, after: CGFloat? = nil) {
    let line = NSMutableAttributedString()
    let paragraphStyle = style(
      in: setting, spacing: after ?? (setting.listed ? ReadingFonts.itemSpacing : ReadingFonts.paragraphSpacing))
    paragraphStyle.paragraphSpacingBefore = before
    if let marker = setting.marker {
      paragraphStyle.firstLineHeadIndent = setting.indent - ReadingFonts.listIndent
      paragraphStyle.tabStops = [NSTextTab(textAlignment: .left, location: setting.indent)]
      var markerAttributes = attributes(font: body)
      markerAttributes[.foregroundColor] = Ink.inkMuted.platform
      line.append(NSAttributedString(string: marker + "\t", attributes: markerAttributes))
    }
    line.append(text)
    line.append(NSAttributedString(string: "\n", attributes: attributes(font: body)))
    line.addAttribute(.paragraphStyle, value: paragraphStyle, range: NSRange(location: 0, length: line.length))
    if setting.quoted {
      line.addAttribute(
        .foregroundColor, value: Ink.inkMuted.platform, range: NSRange(location: 0, length: line.length))
    }
    if let rule = setting.quoteRule {
      line.addAttribute(ReadingRule.quote, value: rule, range: NSRange(location: 0, length: line.length))
    }
    output.append(line)
  }

  /// Marks the last paragraph of the quote just set, for its rule to stop at its last line.
  private func endQuote() {
    let text = output.string as NSString
    guard output.length > 0 else { return }
    let before = text.range(of: "\n", options: .backwards, range: NSRange(location: 0, length: output.length - 1))
    let start = before.location == NSNotFound ? 0 : NSMaxRange(before)
    output.addAttribute(
      ReadingRule.quoteEnds, value: true, range: NSRange(location: start, length: output.length - start))
  }

  private func figure(_ image: PlatformImage, in setting: Setting) {
    let attachment = NSTextAttachment()
    attachment.image = image
    let width = min(image.size.width, max(column - setting.indent, 1))
    attachment.bounds = CGRect(
      x: 0, y: 0, width: width, height: image.size.height * width / max(image.size.width, 1))
    let line = NSMutableAttributedString(attachment: attachment)
    line.append(NSAttributedString(string: "\n", attributes: attributes(font: body)))
    let paragraphStyle = style(in: setting)
    paragraphStyle.paragraphSpacingBefore = 4
    paragraphStyle.paragraphSpacing = 20
    line.addAttribute(.paragraphStyle, value: paragraphStyle, range: NSRange(location: 0, length: line.length))
    output.append(line)
  }

  private func formulaBlock(_ latex: String, in setting: Setting) -> Bool {
    guard let formula = formula(latex, display: true, size: CGFloat(look.size)) else { return false }
    let line = NSMutableAttributedString(attributedString: formula)
    line.append(NSAttributedString(string: "\n", attributes: attributes(font: body)))
    let paragraphStyle = style(in: setting)
    paragraphStyle.alignment = .center
    paragraphStyle.paragraphSpacingBefore = ReadingFonts.paragraphSpacing / 2
    line.addAttribute(.paragraphStyle, value: paragraphStyle, range: NSRange(location: 0, length: line.length))
    output.append(line)
    return true
  }

  /// The formula as one attachment character, or `nil` when SwiftMath cannot read it.
  private func formula(_ latex: String, display: Bool, size: CGFloat) -> NSAttributedString? {
    let ink = dark ? Ink.ink.dark : Ink.ink.light
    var image = MathImage(
      latex: latex.trimmingCharacters(in: .whitespacesAndNewlines), fontSize: display ? size * 1.15 : size,
      textColor: PlatformColor(ink), labelMode: display ? .display : .text, textAlignment: .left)
    let (error, rendered, layout) = image.asImage()
    guard error == nil, let rendered, let layout else { return nil }
    let attachment = NSTextAttachment()
    attachment.image = rendered
    attachment.bounds = CGRect(x: 0, y: -layout.descent, width: rendered.size.width, height: rendered.size.height)
    return NSAttributedString(attachment: attachment)
  }

  private func codeBlock(_ code: String, language: String?, in setting: Setting) {
    let start = output.length
    var lines = code.split(separator: "\n", omittingEmptySubsequences: false)
    if lines.last?.isEmpty == true { lines.removeLast() }
    for (index, line) in lines.enumerated() {
      let place = CodeLine(line: index, of: lines.count)
      let paragraphStyle = style(in: setting, spacing: 0, lineSpacing: 3)
      paragraphStyle.firstLineHeadIndent = setting.indent + ReadingFonts.codePadding
      paragraphStyle.headIndent = setting.indent + ReadingFonts.codePadding
      paragraphStyle.tailIndent = -ReadingFonts.codePadding
      paragraphStyle.lineBreakMode = .byWordWrapping
      if place.opens { paragraphStyle.paragraphSpacingBefore = ReadingFonts.codePadding }
      if place.closes { paragraphStyle.paragraphSpacing = ReadingFonts.paragraphSpacing + ReadingFonts.codePadding }
      var lineAttributes = attributes(font: ReadingFonts.code, style: paragraphStyle)
      lineAttributes[CodeLine.key] = place.rawValue
      output.append(NSAttributedString(string: line + "\n", attributes: lineAttributes))
    }
    for (range, word) in CodeWord.words(in: code, language: language) {
      let shifted = NSRange(location: start + range.location, length: range.length)
      guard NSMaxRange(shifted) <= output.length else { continue }
      output.addAttribute(.foregroundColor, value: Self.color(of: word), range: shifted)
    }
  }

  static func color(of word: CodeWord) -> PlatformColor {
    switch word {
    case .keyword: Ink.codeKeyword.platform
    case .string: Ink.codeString.platform
    case .number: Ink.codeNumber.platform
    case .name: Ink.codeName.platform
    case .comment: Ink.inkMuted.platform
    }
  }

  /// A table as its rows, cells between tabs, in a smaller size: the words the Mac's reader reads from a table.
  private func table(_ table: Markdown.Table, in setting: Setting) {
    let font = PlatformFont.systemFont(ofSize: 14)
    let heading = PlatformFont.systemFont(ofSize: 14, weight: .semibold)
    let header: [NSAttributedString] = Array(table.head.cells.map { inline($0.children, font: heading) })
    guard !header.isEmpty else { return }
    let rows: [[NSAttributedString]] =
      [header] + table.body.rows.map { row in Array(row.cells.map { inline($0.children, font: font) }) }
    let stops = Self.columnStops(of: rows, from: setting.indent)
    for (index, row) in rows.enumerated() {
      let paragraphStyle = style(in: setting, spacing: index == rows.count - 1 ? ReadingFonts.paragraphSpacing : 6)
      paragraphStyle.tabStops = stops
      let line = NSMutableAttributedString()
      for (column, cell) in row.enumerated() {
        if column > 0 { line.append(NSAttributedString(string: "\t", attributes: attributes(font: font))) }
        line.append(cell)
      }
      line.append(NSAttributedString(string: "\n", attributes: attributes(font: font)))
      line.addAttribute(.paragraphStyle, value: paragraphStyle, range: NSRange(location: 0, length: line.length))
      output.append(line)
    }
  }

  /// A tab stop at the start of each column after the first, past the widest cell before it.
  private static func columnStops(of rows: [[NSAttributedString]], from indent: CGFloat) -> [NSTextTab] {
    let columns = rows.map(\.count).max() ?? 0
    var location = indent
    return (0..<max(columns - 1, 0)).map { column in
      let widest = rows.compactMap { column < $0.count ? $0[column].size().width : nil }.max() ?? 0
      location += ceil(widest) + ReadingFonts.columnGap
      return NSTextTab(textAlignment: .left, location: location)
    }
  }

  private func inline(_ children: MarkupChildren, font: PlatformFont) -> NSAttributedString {
    let text = NSMutableAttributedString()
    for child in children { text.append(inline(child, font: font)) }
    return text
  }

  private func inline(_ markup: any Markup, font: PlatformFont) -> NSAttributedString {
    switch markup {
    case let text as Markdown.Text:
      let run = NSMutableAttributedString()
      for piece in FormulaText.split(text.string) {
        if piece.isFormula, let formula = formula(piece.text, display: false, size: font.pointSize) {
          run.append(formula)
        } else {
          run.append(
            NSAttributedString(
              string: piece.isFormula ? "$\(piece.text)$" : piece.text, attributes: attributes(font: font)))
        }
      }
      return run
    case is SoftBreak:
      return NSAttributedString(string: " ", attributes: attributes(font: font))
    case is LineBreak:
      return NSAttributedString(string: "\u{2028}", attributes: attributes(font: font))
    case let code as InlineCode:
      var codeAttributes = attributes(font: ReadingFonts.inlineCode(beside: font))
      codeAttributes[.backgroundColor] = Ink.nest.platform
      return NSAttributedString(string: code.code, attributes: codeAttributes)
    case let strong as Strong:
      return inline(strong.children, font: ReadingFonts.bold(font))
    case let emphasis as Emphasis:
      return inline(emphasis.children, font: ReadingFonts.italic(font))
    case let strike as Strikethrough:
      let text = NSMutableAttributedString(attributedString: inline(strike.children, font: font))
      text.addAttribute(
        .strikethroughStyle, value: NSUnderlineStyle.single.rawValue, range: NSRange(location: 0, length: text.length))
      return text
    case let link as Markdown.Link:
      let text = NSMutableAttributedString(attributedString: inline(link.children, font: font))
      if let destination = link.destination, let url = URL(string: destination) {
        text.addAttribute(.link, value: url, range: NSRange(location: 0, length: text.length))
      }
      return text
    case let image as Markdown.Image:
      var imageAttributes = attributes(font: font)
      imageAttributes[.foregroundColor] = Ink.inkMuted.platform
      return NSAttributedString(string: image.plainText, attributes: imageAttributes)
    case let html as InlineHTML:
      return NSAttributedString(string: html.rawHTML, attributes: attributes(font: font))
    default:
      return inline(markup.children, font: font)
    }
  }

  private func style(
    in setting: Setting, spacing: CGFloat = ReadingFonts.paragraphSpacing,
    lineSpacing: CGFloat? = nil
  ) -> NSMutableParagraphStyle {
    let style = NSMutableParagraphStyle()
    style.lineSpacing = lineSpacing ?? look.lineSpacing
    style.paragraphSpacing = spacing
    style.firstLineHeadIndent = setting.indent
    style.headIndent = setting.indent
    return style
  }

  private func attributes(font: PlatformFont, style: NSParagraphStyle? = nil) -> [NSAttributedString.Key: Any] {
    var attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: Ink.ink.platform]
    if let style { attributes[.paragraphStyle] = style }
    return attributes
  }
}
