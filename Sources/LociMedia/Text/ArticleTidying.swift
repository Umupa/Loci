import Foundation
import LociModel
import Markdown

/// Tidying an article: the text cut into pieces a model rewrites one at a time, and the checks a rewritten piece
/// must pass before it may take the original's place. Tidying leaves no copy of the original behind, so a piece
/// that loses a picture, changes code, makes up a link or drops much of the text is refused.
public enum ArticleTidying {
  /// Pieces of about `size` characters that join back, with line breaks, into `markdown`. A piece ends before a
  /// heading once it is half full, so sections stay together.
  public static func pieces(of markdown: String, size: Int = 3500) -> [String] {
    let lines = markdown.components(separatedBy: "\n")
    let starts = Document(parsing: markdown).children.compactMap { block -> (line: Int, heading: Bool)? in
      guard let line = block.range?.lowerBound.line, line > 1 else { return nil }
      return (line - 1, block is Heading)
    }
    func characters(_ range: Range<Int>) -> Int { lines[range].reduce(0) { $0 + $1.count + 1 } }
    var cuts: [Int] = []
    var length = characters(0..<(starts.first?.line ?? lines.count))
    for (index, start) in starts.enumerated() {
      let block = characters(start.line..<(index + 1 < starts.count ? starts[index + 1].line : lines.count))
      if length > 0, length + block > size || (start.heading && length * 2 >= size) {
        cuts.append(start.line)
        length = 0
      }
      length += block
    }
    return zip([0] + cuts, cuts + [lines.count]).map { lines[$0..<$1].joined(separator: "\n") }
  }

  /// Why `tidied` cannot replace `original`, or `nil` when it can. When `isEdge` is `true` (first or last piece),
  /// boilerplate stripping may remove peripheral decorative images and more surrounding site text.
  public static func problem(tidying original: String, into tidied: String, isEdge: Bool = false) -> TidyProblem? {
    let before = Contents(original)
    let after = Contents(tidied)
    guard !after.text.isEmpty || before.text.isEmpty else { return .empty }
    if !picturesMatch(before: before.pictures, after: after.pictures, isEdge: isEdge) { return .pictures }
    if !codeMatches(before: before.code, after: after.code) { return .code }
    let allowedLinks = before.links.union(before.pictures)
    guard after.links.isSubset(of: allowedLinks) else { return .links }
    if before.text.count >= 500 {
      let factor = isEdge ? 5 : 2
      if after.text.count * factor < before.text.count { return .shorter }
    }
    if after.text.count > before.text.count * 13 / 10 + 100 { return .longer }
    return nil
  }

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

  private static func picturesMatch(before: [String], after: [String], isEdge: Bool) -> Bool {
    let beforeCounts = multiset(before)
    let afterCounts = multiset(after)
    for (url, count) in afterCounts where count > (beforeCounts[url] ?? 0) {
      return false
    }
    for (url, count) in beforeCounts {
      let kept = afterCounts[url] ?? 0
      if kept == count { continue }
      if isDecorativePicture(url) || (isEdge && !after.isEmpty) { continue }
      return false
    }
    return true
  }

  private static func isDecorativePicture(_ url: String) -> Bool {
    let lower = url.lowercased()
    let markers = ["avatar", "icon", "badge", "logo", "favicon", "qrcode", "share", "thumb", "author", "profile"]
    return markers.contains { lower.contains($0) }
  }

  private static func codeMatches(before: [String], after: [String]) -> Bool {
    let beforeNormalized = before.map(normalizeCode).filter { !isIgnoredCode($0) }
    let afterNormalized = after.map(normalizeCode).filter { !isIgnoredCode($0) }
    let beforeCounts = multiset(beforeNormalized)
    let afterCounts = multiset(afterNormalized)
    for (block, count) in afterCounts {
      guard (beforeCounts[block] ?? 0) >= count else { return false }
    }
    for (block, count) in beforeCounts {
      guard (afterCounts[block] ?? 0) >= count else { return false }
    }
    return true
  }

  private static func normalizeCode(_ code: String) -> String {
    code.replacing("\r\n", with: "\n")
      .components(separatedBy: "\n")
      .map { $0.replacingOccurrences(of: #"[ \t]+$"#, with: "", options: .regularExpression) }
      .joined(separator: "\n")
      .trimmingCharacters(in: .newlines)
  }

  private static func isIgnoredCode(_ code: String) -> Bool {
    let trimmed = code.trimmingCharacters(in: .whitespacesAndNewlines)
    if trimmed.isEmpty { return true }
    if trimmed.lowercased() == "copy" { return true }
    return trimmed.allSatisfy { $0.isNumber || $0.isWhitespace }
  }

  private static func multiset(_ values: [String]) -> [String: Int] {
    var counts: [String: Int] = [:]
    for value in values { counts[value, default: 0] += 1 }
    return counts
  }

  private static func pairs(_ text: String) -> Set<String> {
    let characters = Array(text.lowercased().filter { !$0.isWhitespace && !$0.isPunctuation })
    return Set(zip(characters, characters.dropFirst()).map { String([$0, $1]) })
  }

  private static func alike(_ one: Set<String>, _ other: Set<String>) -> Double {
    let all = one.union(other).count
    return all == 0 ? 0 : Double(one.intersection(other).count) / Double(all)
  }

  private static func plain(_ markdown: String) -> String {
    Contents(markdown).text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
  }
}

/// Why a tidied piece of an article cannot take the original's place.
public enum TidyProblem: String, Error, Hashable, Sendable {
  case empty, pictures, code, links, shorter, longer

  public var reason: String {
    switch self {
    case .empty: "the tidied text came back empty"
    case .pictures: "the tidied text does not keep every picture"
    case .code: "the tidied text changes a code block"
    case .links: "the tidied text links somewhere the article does not"
    case .shorter: "the tidied text leaves out too much of the article"
    case .longer: "the tidied text adds words the article does not have"
    }
  }
}

private struct Contents: MarkupWalker {
  var text = ""
  var pictures: [String] = []
  var code: [String] = []
  var links: Set<String> = []

  init(_ markdown: String) {
    visit(Document(parsing: markdown))
  }

  mutating func visitText(_ piece: Markdown.Text) {
    text += piece.string + " "
    for match in piece.string.matches(of: /https?:\/\/[^\s<>)\]]+/) {
      links.insert(Self.normalizeURL(String(match.output)))
    }
  }

  mutating func visitInlineCode(_ inlineCode: InlineCode) {
    text += inlineCode.code + " "
  }

  mutating func visitCodeBlock(_ codeBlock: CodeBlock) {
    code.append(codeBlock.code.trimmingCharacters(in: .newlines))
  }

  mutating func visitImage(_ image: Markdown.Image) {
    if let source = image.source { pictures.append(Self.normalizeURL(source)) }
    descendInto(image)
  }

  mutating func visitLink(_ link: Markdown.Link) {
    if let destination = link.destination { links.insert(Self.normalizeURL(destination)) }
    descendInto(link)
  }

  mutating func visitHTMLBlock(_ html: HTMLBlock) {
    consumeHTML(html.rawHTML)
  }

  mutating func visitInlineHTML(_ html: InlineHTML) {
    consumeHTML(html.rawHTML)
  }

  private mutating func consumeHTML(_ raw: String) {
    pictures += Self.sources(in: raw).map(Self.normalizeURL)
    for href in Self.hrefs(in: raw) { links.insert(Self.normalizeURL(href)) }
    let visible =
      raw
      .replacingOccurrences(of: #"<script[^>]*>[\s\S]*?</script>"#, with: " ", options: .regularExpression)
      .replacingOccurrences(of: #"<style[^>]*>[\s\S]*?</style>"#, with: " ", options: .regularExpression)
      .replacingOccurrences(of: #"<[^>]+>"#, with: " ", options: .regularExpression)
      .replacing("&amp;", with: "&")
      .replacing("&nbsp;", with: " ")
      .trimmingCharacters(in: .whitespacesAndNewlines)
    if !visible.isEmpty { text += visible + " " }
  }

  private static func sources(in html: String) -> [String] {
    let doubleQuoted = html.matches(of: /<img[^>]*?\ssrc="([^"]+)"/).map { String($0.output.1) }
    let singleQuoted = html.matches(of: /<img[^>]*?\ssrc='([^']+)'/).map { String($0.output.1) }
    return doubleQuoted + singleQuoted
  }

  private static func hrefs(in html: String) -> [String] {
    let doubleQuoted = html.matches(of: /<a[^>]*?\shref="([^"]+)"/).map { String($0.output.1) }
    let singleQuoted = html.matches(of: /<a[^>]*?\shref='([^']+)'/).map { String($0.output.1) }
    return doubleQuoted + singleQuoted
  }

  private static func normalizeURL(_ raw: String) -> String {
    let decoded = raw.replacing("&amp;", with: "&").trimmingCharacters(in: .whitespacesAndNewlines)
    guard var components = URLComponents(string: decoded), let items = components.queryItems, !items.isEmpty else {
      return decoded
    }
    let filtered = items.filter { item in
      let name = item.name.lowercased()
      return !name.hasPrefix("utm_") && name != "fbclid" && name != "gclid"
    }
    components.queryItems = filtered.isEmpty ? nil : filtered
    return components.string ?? decoded
  }
}
