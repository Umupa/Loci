import Foundation
import Markdown
import NaturalLanguage

/// The passages of an article: each heading and each paragraph, also inside lists and quotes, as the Markdown the
/// parser writes back for it. Code, tables, raw HTML, pictures standing alone and display formulas are not
/// passages. The reader finds a passage's translation by the same Markdown.
public enum ArticlePassages {
  /// In reading order, each once, as key points count them. `title` heads the article when its text does not start
  /// with a title of its own, as the reader shows it.
  public static func of(_ markdown: String, title: String? = nil) -> [String] {
    passages(of: markdown, title: title, proseBlocks: false)
  }

  /// What is translated, in reading order, each once: the passages, and each code block that is a `ProseBlock`,
  /// whole, fences and all.
  public static func translatable(_ markdown: String, title: String? = nil) -> [String] {
    passages(of: markdown, title: title, proseBlocks: true)
  }

  private static func passages(of markdown: String, title: String?, proseBlocks: Bool) -> [String] {
    var passages: [String] = []
    var seen: Set<String> = []
    func visit(_ markup: any Markup) {
      switch markup {
      case let heading as Heading:
        if isTranslatable(heading) { add(heading) }
      case let paragraph as Paragraph:
        if isTranslatable(paragraph) { add(paragraph) }
      case let code as CodeBlock:
        if proseBlocks, ProseBlock.isProse(code.code, language: code.language) { add(code) }
      case is HTMLBlock, is Table, is ThematicBreak:
        break
      default:
        for child in markup.children { visit(child) }
      }
    }
    func add(_ markup: any Markup) {
      let source = source(of: markup)
      guard !source.isEmpty, seen.insert(source).inserted else { return }
      passages.append(source)
    }
    for child in Document(parsing: titled(markdown, title)).children { visit(child) }
    return passages
  }

  /// The article as the reader shows it: with `title` as its first heading unless it starts with one.
  public static func titled(_ markdown: String, _ title: String?) -> String {
    guard let title, !markdown.hasPrefix("# ") else { return markdown }
    return "# \(title)\n\n" + markdown
  }

  /// The Markdown a heading, paragraph or prose block is known by.
  public static func source(of markup: any Markup) -> String {
    markup.detachedFromParent.format().trimmingCharacters(in: .whitespacesAndNewlines)
  }

  /// Whether a heading carries natural-language prose words rather than only code, math, URLs, or numbers.
  public static func isTranslatable(_ heading: Heading) -> Bool {
    var prose = ProseExtractor()
    prose.visit(heading)
    return hasLetters(in: stripMathAndURLs(from: prose.text))
  }

  /// A picture on its own, a display or inline-only formula, pure inline code, or a bare URL/path has nothing to translate.
  public static func isTranslatable(_ paragraph: Paragraph) -> Bool {
    if paragraph.childCount == 1, paragraph.child(at: 0) is Markdown.Image { return false }
    let plain = paragraph.plainText.trimmingCharacters(in: .whitespacesAndNewlines)
    if isDisplayMath(plain) || isBareURLOrPath(plain) { return false }
    var prose = ProseExtractor()
    prose.visit(paragraph)
    return hasLetters(in: stripMathAndURLs(from: prose.text))
  }

  /// Fast 0ms local check returning `false` for non-prose fenced code blocks, pure math blocks, thematic breaks,
  /// pure URLs/paths, inline-only code, or numeric/symbol-only text that needs no LLM translation.
  public static func hasTranslatableWords(in text: String) -> Bool {
    !translatableProse(of: text).isEmpty
  }

  private static let nonLatinPrimaries: Set<String> = [
    "zh", "ja", "ko", "ru", "uk", "bg", "ar", "he", "el", "th", "hi", "bn", "ta", "fa", "ka", "hy",
  ]

  /// Filters `passages` to those needing translation into `targetLanguage`, reusing a single `NLLanguageRecognizer`
  /// across the whole document instead of allocating one recognizer per paragraph.
  public static func filterTranslatable(_ passages: [String], into targetLanguage: String) -> [String] {
    guard !passages.isEmpty else { return [] }
    let targetPrimary = primaryTag(targetLanguage)
    var recognizer: NLLanguageRecognizer?
    return passages.filter { passage in
      needsTranslation(passage, targetPrimary: targetPrimary, recognizer: &recognizer)
    }
  }

  /// Whether `passage` needs translation into BCP 47 `targetLanguage`, returning `false` in 0ms for non-translatable
  /// code/math/URL/number blocks or passages already unmistakably written in `targetLanguage`.
  public static func needsTranslation(_ passage: String, into targetLanguage: String) -> Bool {
    var recognizer: NLLanguageRecognizer?
    return needsTranslation(passage, targetPrimary: primaryTag(targetLanguage), recognizer: &recognizer)
  }

  private static func needsTranslation(
    _ passage: String, targetPrimary: String, recognizer: inout NLLanguageRecognizer?
  ) -> Bool {
    let stripped = translatableProse(of: passage)
    guard !stripped.isEmpty else { return false }
    guard !targetPrimary.isEmpty else { return true }
    if isAlreadyInTargetScript(stripped, primary: targetPrimary) { return false }
    if nonLatinPrimaries.contains(targetPrimary), stripped.utf8.allSatisfy({ $0 < 0x80 }) {
      return true
    }
    guard stripped.count >= 24 else { return true }
    let active = recognizer ?? NLLanguageRecognizer()
    active.reset()
    active.processString(stripped)
    recognizer = active
    let hypotheses = active.languageHypotheses(withMaximum: 2)
    guard let dominant = active.dominantLanguage,
      let confidence = hypotheses[dominant], confidence >= 0.85
    else { return true }
    return primaryTag(dominant.rawValue) != targetPrimary
  }

  private static func translatableProse(of raw: String) -> String {
    let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return "" }
    if isFencedCodeBlock(trimmed) {
      let document = Document(parsing: trimmed)
      guard document.childCount == 1, let block = document.child(at: 0) as? CodeBlock,
        ProseBlock.isProse(block.code, language: block.language)
      else { return "" }
      return proseText(in: block.code)
    }
    guard !isThematicBreak(trimmed), !isDisplayMath(trimmed), !isBareURLOrPath(trimmed) else { return "" }
    return proseText(in: trimmed)
  }

  private static func proseText(in text: String) -> String {
    let withoutCode = stripCodeAndMarkdownLinks(from: text)
    let withoutMath = stripMathAndURLs(from: withoutCode).trimmingCharacters(in: .whitespacesAndNewlines)
    guard hasLetters(in: withoutMath) else { return "" }
    return withoutMath
  }

  private static func isThematicBreak(_ trimmed: String) -> Bool {
    guard trimmed.count >= 3 else { return false }
    var mark: Character?
    var count = 0
    for ch in trimmed where !ch.isWhitespace {
      guard ch == "-" || ch == "*" || ch == "_" else { return false }
      if let existing = mark, existing != ch { return false }
      mark = ch
      count += 1
    }
    return count >= 3
  }

  private static func isFencedCodeBlock(_ trimmed: String) -> Bool {
    for fenceChar: Character in ["`", "~"] {
      let fenceCount = trimmed.prefix { $0 == fenceChar }.count
      guard fenceCount >= 3 else { continue }
      let openFence = String(repeating: fenceChar, count: fenceCount)
      guard let newline = trimmed.firstIndex(of: "\n") else { return false }
      let lastLine =
        trimmed[trimmed.index(after: newline)...]
        .split(separator: "\n", omittingEmptySubsequences: false)
        .last?
        .trimmingCharacters(in: .whitespaces) ?? ""
      if lastLine.hasPrefix(openFence), lastLine.allSatisfy({ $0 == fenceChar }) {
        return true
      }
    }
    return false
  }

  private static func isDisplayMath(_ trimmed: String) -> Bool {
    if trimmed.count >= 4, trimmed.hasPrefix("$$"), trimmed.hasSuffix("$$") {
      let inner = trimmed.dropFirst(2).dropLast(2)
      return !inner.contains("$$")
    }
    if trimmed.count >= 4, trimmed.hasPrefix("\\["), trimmed.hasSuffix("\\]") {
      return true
    }
    return false
  }

  private static func stripCodeAndMarkdownLinks(from text: String) -> String {
    var source = text
    while source.first == "#" { source.removeFirst() }
    var out = ""
    out.reserveCapacity(source.count)
    var index = source.startIndex
    while index < source.endIndex {
      let ch = source[index]
      if ch == "`" {
        var tickEnd = index
        while tickEnd < source.endIndex, source[tickEnd] == "`" { tickEnd = source.index(after: tickEnd) }
        let ticks = source[index..<tickEnd]
        if let close = source.range(of: ticks, range: tickEnd..<source.endIndex) {
          out.append(" ")
          index = close.upperBound
          continue
        }
      }
      if ch == "!", source.index(after: index) < source.endIndex, source[source.index(after: index)] == "[",
        let closeBracket = source[source.index(index, offsetBy: 2)...].firstIndex(of: "]"),
        source.index(after: closeBracket) < source.endIndex,
        source[source.index(after: closeBracket)] == "(",
        let closeParen = source[source.index(after: closeBracket)...].firstIndex(of: ")")
      {
        index = source.index(after: closeParen)
        continue
      }
      if ch == "[",
        let closeBracket = source[source.index(after: index)...].firstIndex(of: "]"),
        source.index(after: closeBracket) < source.endIndex,
        source[source.index(after: closeBracket)] == "(",
        let closeParen = source[source.index(after: closeBracket)...].firstIndex(of: ")")
      {
        let label = String(source[source.index(after: index)..<closeBracket])
        if !isBareURLOrPath(label) {
          out.append(label)
        }
        index = source.index(after: closeParen)
        continue
      }
      if "*_~>".contains(ch) {
        index = source.index(after: index)
        continue
      }
      out.append(ch)
      index = source.index(after: index)
    }
    return out
  }

  private static func stripMathAndURLs(from text: String) -> String {
    var noMath = ""
    noMath.reserveCapacity(text.count)
    var index = text.startIndex
    while index < text.endIndex {
      if text[index...].hasPrefix("$$"),
        let close = text.range(of: "$$", range: text.index(index, offsetBy: 2)..<text.endIndex)
      {
        noMath.append(" ")
        index = close.upperBound
        continue
      }
      if text[index...].hasPrefix("\\["),
        let close = text.range(of: "\\]", range: text.index(index, offsetBy: 2)..<text.endIndex)
      {
        noMath.append(" ")
        index = close.upperBound
        continue
      }
      if text[index...].hasPrefix("\\("),
        let close = text.range(of: "\\)", range: text.index(index, offsetBy: 2)..<text.endIndex)
      {
        noMath.append(" ")
        index = close.upperBound
        continue
      }
      if text[index] == "$", let closeEnd = closingInlineMath(in: text, from: index) {
        noMath.append(" ")
        index = closeEnd
        continue
      }
      noMath.append(text[index])
      index = text.index(after: index)
    }
    let tokens = noMath.split(whereSeparator: \.isWhitespace).filter { token in
      !isBareURLOrPath(String(token))
    }
    return tokens.joined(separator: " ")
  }

  private static func closingInlineMath(in text: String, from open: String.Index) -> String.Index? {
    let afterOpen = text.index(after: open)
    guard afterOpen < text.endIndex, !text[afterOpen].isWhitespace, text[afterOpen] != "$" else { return nil }
    var cursor = afterOpen
    while cursor < text.endIndex {
      let ch = text[cursor]
      if ch == "\n" { return nil }
      if ch == "\\", text.index(after: cursor) < text.endIndex {
        cursor = text.index(cursor, offsetBy: 2)
        continue
      }
      if ch == "$" {
        let before = text[text.index(before: cursor)]
        let after = text.index(after: cursor)
        let followedByDigit = after < text.endIndex && text[after].isNumber
        if !before.isWhitespace, !followedByDigit {
          return after
        }
        return nil
      }
      cursor = text.index(after: cursor)
    }
    return nil
  }

  private static func hasLetters(in text: String) -> Bool {
    text.contains { $0.isLetter }
  }

  private static func isAlreadyInTargetScript(_ text: String, primary: String) -> Bool {
    let letters = text.unicodeScalars.filter { $0.properties.isAlphabetic }
    guard letters.count >= 6 else { return false }
    switch primary {
    case "zh":
      let cjk = letters.count { isCJKUnified($0) }
      let kana = letters.count { isKana($0) }
      return kana == 0 && Double(cjk) / Double(letters.count) >= 0.8
    case "ja":
      let kana = letters.count { isKana($0) }
      let cjk = letters.count { isCJKUnified($0) }
      return kana >= 2 && Double(kana + cjk) / Double(letters.count) >= 0.8
    case "ko":
      let hangul = letters.count { (0xAC00...0xD7AF).contains($0.value) || (0x1100...0x11FF).contains($0.value) }
      return Double(hangul) / Double(letters.count) >= 0.8
    default:
      return false
    }
  }

  private static func isCJKUnified(_ scalar: Unicode.Scalar) -> Bool {
    (0x4E00...0x9FFF).contains(scalar.value) || (0x3400...0x4DBF).contains(scalar.value)
  }

  private static func isKana(_ scalar: Unicode.Scalar) -> Bool {
    (0x3040...0x309F).contains(scalar.value) || (0x30A0...0x30FF).contains(scalar.value)
  }

  private static func isBareURLOrPath(_ text: String) -> Bool {
    var slice = Substring(text)
    while let first = slice.first, first.isWhitespace || first == "<" || first == "(" {
      slice.removeFirst()
    }
    while let last = slice.last, last.isWhitespace || last == ">" || last == ")" {
      slice.removeLast()
    }
    guard !slice.isEmpty, !slice.contains(where: \.isWhitespace) else { return false }
    if slice.hasPrefix("/") || slice.hasPrefix("./") || slice.hasPrefix("~/"), slice.contains("/") {
      return true
    }
    let lower = slice.lowercased()
    return lower.hasPrefix("http:") || lower.hasPrefix("https:") || lower.hasPrefix("www.")
  }

  private static func plainText(of markdown: String) -> String {
    let document = Document(parsing: markdown)
    if document.childCount == 1, let block = document.child(at: 0) as? CodeBlock {
      return block.code.trimmingCharacters(in: .whitespacesAndNewlines)
    }
    let stripped = markdown.replacingOccurrences(
      of: #"^#{1,6}\s+"#, with: "", options: .regularExpression)
    return Document(parsing: stripped).format()
      .replacingOccurrences(of: #"\[([^\]]+)\]\([^\)]+\)"#, with: "$1", options: .regularExpression)
      .replacingOccurrences(of: #"[`*_~]"#, with: "", options: .regularExpression)
      .trimmingCharacters(in: .whitespacesAndNewlines)
  }

  private static func primaryTag(_ tag: String) -> String {
    String(tag.split(whereSeparator: { $0 == "-" || $0 == "_" }).first ?? "").lowercased()
  }
}

private struct ProseExtractor: MarkupWalker {
  var text = ""

  mutating func visitText(_ piece: Markdown.Text) {
    text += piece.string + " "
  }

  mutating func visitInlineCode(_ inlineCode: InlineCode) {
    text += " "
  }

  mutating func visitImage(_ image: Markdown.Image) {}

  mutating func visitLink(_ link: Markdown.Link) {
    let label = link.plainText.trimmingCharacters(in: .whitespacesAndNewlines)
    let lower = label.lowercased()
    if !label.contains(where: \.isWhitespace),
      lower.hasPrefix("http:") || lower.hasPrefix("https:") || lower.hasPrefix("www.")
    {
      return
    }
    descendInto(link)
  }
}
