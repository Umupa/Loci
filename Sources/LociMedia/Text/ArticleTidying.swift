import Foundation
import LociModel
import Markdown

/// Following an article's passages and highlights from its text before tidying to its text after.
public enum ArticleTidying {
  /// For each passage as `ArticlePassages` cut it before tidying, the same passage after: the one with the same
  /// Markdown, else the same words, else the one whose words are most alike, `minimumSimilarity` at least; `nil`
  /// when none is. Precomputes bigrams in O((M+N)*L).
  public static func passages(_ old: [String], in tidied: [String], minimumSimilarity: Double = 0.75) -> [String?] {
    let exact = Set(tidied)
    let words = tidied.map(plain)
    var firstByPlain: [String: String] = [:]
    for (index, word) in words.enumerated() where firstByPlain[word] == nil {
      firstByPlain[word] = tidied[index]
    }
    let tidiedPairs = words.map(Self.pairs)
    return old.map { passage in
      if exact.contains(passage) { return passage }
      let text = plain(passage)
      guard !text.isEmpty else { return nil }
      if let same = firstByPlain[text] { return same }
      let pairs = Self.pairs(text)
      var bestIndex: Int?
      var bestShare = 0.0
      for index in tidiedPairs.indices {
        let share = Self.alike(pairs, tidiedPairs[index])
        if share > bestShare {
          bestShare = share
          bestIndex = index
        }
      }
      guard let bestIndex, bestShare >= minimumSimilarity else { return nil }
      return tidied[bestIndex]
    }
  }

  /// Relocates a `TextQuote` whose exact text no longer matches `tidied` after tidying; returns `nil` if the
  /// quote already resolves in `tidied` or if no confident match can be found.
  public static func relocate(_ quote: TextQuote, in tidied: String) -> TextQuote? {
    guard quote.range(in: tidied) == nil else { return nil }
    let targetPlain = plain(quote.text)
    guard !targetPlain.isEmpty else { return nil }
    let candidates = ArticlePassages.of(tidied)
    let matches = passages([quote.text], in: candidates, minimumSimilarity: 0.72)
    if let matched = matches.first ?? nil, let range = tidied.range(of: matched, options: .literal) {
      if let inner = bestSubstringRange(of: targetPlain, in: matched, within: range, of: tidied) {
        return try? TextQuote(quoting: inner, in: tidied)
      }
      return try? TextQuote(quoting: range, in: tidied)
    }
    return nil
  }

  private static func bestSubstringRange(
    of plainTarget: String, in passage: String, within passageRange: Range<String.Index>, of full: String
  ) -> Range<String.Index>? {
    if let direct = passage.range(of: plainTarget, options: .caseInsensitive) {
      let startOffset = passage.distance(from: passage.startIndex, to: direct.lowerBound)
      let endOffset = passage.distance(from: passage.startIndex, to: direct.upperBound)
      let lower = full.index(passageRange.lowerBound, offsetBy: startOffset)
      let upper = full.index(passageRange.lowerBound, offsetBy: endOffset)
      return lower..<upper
    }
    return nil
  }

  private static func pairs(_ text: String) -> Set<String> {
    let characters = Array(text.lowercased().filter { !$0.isWhitespace && !$0.isPunctuation })
    return Set(zip(characters, characters.dropFirst()).map { String([$0, $1]) })
  }

  private static func alike(_ one: Set<String>, _ other: Set<String>) -> Double {
    let all = one.union(other).count
    return all == 0 ? 0 : Double(one.intersection(other).count) / Double(all)
  }

  /// The words of `markdown` as a reader sees them.
  static func plain(_ markdown: String) -> String {
    plain(Document(parsing: markdown))
  }

  /// The visible words of an already-parsed `Markup` subtree without re-formatting or re-parsing Markdown.
  static func plain(_ markup: any Markup) -> String {
    var walker = VisibleWords()
    walker.visit(markup)
    return walker.text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
  }
}

private struct VisibleWords: MarkupWalker {
  var text = ""

  init() {}

  mutating func visitText(_ piece: Markdown.Text) {
    text += piece.string + " "
  }

  mutating func visitInlineCode(_ inlineCode: InlineCode) {
    text += inlineCode.code + " "
  }

  mutating func visitHTMLBlock(_ html: HTMLBlock) {
    text += Self.visible(html.rawHTML)
  }

  mutating func visitInlineHTML(_ html: InlineHTML) {
    text += Self.visible(html.rawHTML)
  }

  private static func visible(_ html: String) -> String {
    html
      .replacingOccurrences(of: #"<(script|style)[^>]*>[\s\S]*?</\1>"#, with: " ", options: .regularExpression)
      .replacingOccurrences(of: #"<[^>]+>"#, with: " ", options: .regularExpression)
      .replacing("&amp;", with: "&")
      .replacing("&nbsp;", with: " ")
  }
}
