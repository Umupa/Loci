import Foundation
import Markdown

/// An article's top-level blocks, numbered from 1, so a model can say what to change about each without writing
/// any of them again. Tidying costs the model a few numbers instead of the whole text, and nothing it answers can
/// change a word, a link or a line of code.
public struct ArticleSurvey: Sendable {
  enum Kind: Hashable, Sendable {
    case heading(Int)
    case text, code, picture, table
  }

  struct Block: Sendable {
    let kind: Kind
    let markdown: String
    /// The words a reader sees.
    let words: String
  }

  let blocks: [Block]

  public init(_ markdown: String) {
    let lines = markdown.components(separatedBy: "\n")
    let children = Array(Document(parsing: markdown).children)
    let starts = children.map { max(0, ($0.range?.lowerBound.line ?? 1) - 1) }
    blocks = children.indices.map { index in
      let end = index + 1 < children.count ? starts[index + 1] : lines.count
      let source = lines[starts[index]..<max(starts[index], end)].joined(separator: "\n")
      return Block(
        kind: Self.kind(of: children[index]), markdown: source.trimmingCharacters(in: .newlines),
        words: Self.words(of: children[index]))
    }
  }

  public var isEmpty: Bool { blocks.isEmpty }

  /// One line for each block: its number, what it is, and how it begins.
  public var listing: String {
    let budget = min(160, max(48, 36_000 / max(1, blocks.count)))
    return blocks.enumerated().map { index, block in
      "\(index + 1) \(Self.label(block.kind)) \(Self.excerpt(block.words, budget))"
    }.joined(separator: "\n")
  }

  private static func label(_ kind: Kind) -> String {
    switch kind {
    case .heading(let level): "h\(level)"
    case .text: "p"
    case .code: "code"
    case .picture: "img"
    case .table: "table"
    }
  }

  private static func excerpt(_ words: String, _ budget: Int) -> String {
    let flat = words.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    guard flat.count > budget else { return flat }
    return "\(flat.prefix(budget))… (\(flat.count) characters)"
  }

  private static func kind(of markup: any Markup) -> Kind {
    switch markup {
    case let heading as Heading: .heading(heading.level)
    case is CodeBlock: .code
    case is Markdown.Table: .table
    case let paragraph as Paragraph where paragraph.children.allSatisfy({ $0 is Markdown.Image || $0 is SoftBreak }):
      .picture
    default: .text
    }
  }

  private static func words(of markup: any Markup) -> String {
    if let code = markup as? CodeBlock { return code.code }
    if let picture = markup.children.first(where: { $0 is Markdown.Image }) as? Markdown.Image, markup.childCount == 1 {
      return picture.plainText
    }
    return ArticleTidying.plain(markup.format())
  }
}

/// What to change about an article's blocks, by their numbers in `ArticleSurvey`.
public struct ArticleEdits: Hashable, Sendable {
  /// Blocks the web site put around the text.
  public var dropped: Set<Int>
  /// The level a heading should have.
  public var headings: [Int: Int]
  /// The language of a code block that names none.
  public var languages: [Int: String]

  public init(dropped: Set<Int> = [], headings: [Int: Int] = [:], languages: [Int: String] = [:]) {
    self.dropped = dropped
    self.headings = headings
    self.languages = languages
  }
}

extension ArticleSurvey {
  /// The longest a block in the middle of the text may be and still be dropped: a share label, not a paragraph.
  static let longestInnerDrop = 160
  /// The longest a passage at either end may be and still be dropped: a card or an author's note.
  static let longestEdgeDrop = 400
  /// The share of the words that may go in all.
  static let largestDrop = 0.4

  /// The article with `edits` made. Edits that would cost the reader something are left out: code always stays, a
  /// long passage does too, a picture goes only from the edges of the text, and when more than two fifths of the
  /// words would go, none do.
  public func applying(_ edits: ArticleEdits) -> String {
    let dropped = safeDrops(edits.dropped)
    let kept = blocks.enumerated().compactMap { index, block -> String? in
      let number = index + 1
      guard !dropped.contains(number) else { return nil }
      switch block.kind {
      case .heading(let level):
        guard let wanted = edits.headings[number], (1...6).contains(wanted), wanted != level else {
          return block.markdown
        }
        return Self.heading(block.markdown, level: wanted)
      case .code:
        return edits.languages[number].map { Self.fence(block.markdown, language: $0) } ?? block.markdown
      case .text, .picture, .table:
        return block.markdown
      }
    }
    return kept.filter { !$0.isEmpty }.joined(separator: "\n\n") + "\n"
  }

  private func safeDrops(_ wanted: Set<Int>) -> Set<Int> {
    let numbers = blocks.indices.map { $0 + 1 }
    let head = Set(numbers.prefix { wanted.contains($0) })
    let foot = Set(numbers.reversed().prefix { wanted.contains($0) })
    let edges = head.union(foot)
    let safe = wanted.filter { number in
      guard blocks.indices.contains(number - 1) else { return false }
      let block = blocks[number - 1]
      switch block.kind {
      case .code: return false
      case .picture, .table: return edges.contains(number)
      case .heading, .text:
        return block.words.count <= (edges.contains(number) ? Self.longestEdgeDrop : Self.longestInnerDrop)
      }
    }
    let all = blocks.reduce(0) { $0 + $1.words.count }
    let gone = safe.reduce(0) { $0 + blocks[$1 - 1].words.count }
    return Double(gone) > Double(all) * Self.largestDrop ? [] : safe
  }

  private static func heading(_ markdown: String, level: Int) -> String {
    let marks = String(repeating: "#", count: level)
    if markdown.hasPrefix("#") { return marks + markdown.drop { $0 == "#" } }
    var lines = markdown.components(separatedBy: "\n")
    guard lines.count >= 2, let rule = lines.last?.trimmingCharacters(in: .whitespaces),
      !rule.isEmpty, rule.allSatisfy({ $0 == "=" || $0 == "-" })
    else { return markdown }
    lines.removeLast()
    return marks + " " + lines.map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: " ")
  }

  private static func fence(_ markdown: String, language: String) -> String {
    let name = language.trimmingCharacters(in: .whitespaces).lowercased()
    guard !name.isEmpty, name.allSatisfy({ $0.isLetter || $0.isNumber || "+-#".contains($0) }),
      let end = markdown.firstIndex(of: "\n")
    else { return markdown }
    let opening = markdown[..<end]
    guard opening.hasPrefix("```") || opening.hasPrefix("~~~"), Set(opening).count == 1 else { return markdown }
    return opening + name + markdown[end...]
  }
}
