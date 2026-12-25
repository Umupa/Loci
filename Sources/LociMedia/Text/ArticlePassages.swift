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
        add(heading)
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

  /// A picture on its own, a display formula, or a bare URL or file path has nothing to translate.
  public static func isTranslatable(_ paragraph: Paragraph) -> Bool {
    if paragraph.childCount == 1, paragraph.child(at: 0) is Markdown.Image { return false }
    let plain = paragraph.plainText.trimmingCharacters(in: .whitespacesAndNewlines)
    if plain.count > 4, plain.hasPrefix("$$"), plain.hasSuffix("$$") { return false }
    if isBareURLOrPath(plain) { return false }
    return plain.contains { $0.isLetter }
  }

  /// Whether `passage` needs translation into BCP 47 `targetLanguage`, returning `false` for passages
  /// that are already unmistakably written in `targetLanguage` or are bare URLs/paths.
  public static func needsTranslation(_ passage: String, into targetLanguage: String) -> Bool {
    let stripped = plainText(of: passage)
    guard !stripped.isEmpty, !isBareURLOrPath(stripped) else { return false }
    let targetPrimary = primaryTag(targetLanguage)
    guard !targetPrimary.isEmpty else { return true }
    if isAlreadyInTargetScript(stripped, primary: targetPrimary) { return false }
    guard stripped.count >= 24 else { return true }
    let recognizer = NLLanguageRecognizer()
    recognizer.processString(stripped)
    let hypotheses = recognizer.languageHypotheses(withMaximum: 2)
    guard let dominant = recognizer.dominantLanguage,
      let confidence = hypotheses[dominant], confidence >= 0.85
    else { return true }
    return primaryTag(dominant.rawValue) != targetPrimary
  }

  private static func isAlreadyInTargetScript(_ text: String, primary: String) -> Bool {
    let letters = text.unicodeScalars.filter { CharacterSet.letters.contains($0) }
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
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty, !trimmed.contains(where: \.isWhitespace) else { return false }
    if trimmed.hasPrefix("http://") || trimmed.hasPrefix("https://") || trimmed.hasPrefix("www.") { return true }
    if trimmed.hasPrefix("/") || trimmed.hasPrefix("./") || trimmed.hasPrefix("~/"), trimmed.contains("/") {
      return true
    }
    return false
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
