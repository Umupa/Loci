import Foundation

/// A document the companion wrote in a reply, in a `loci-doc` block: shown as a card.
struct ReplyDocument: Equatable {
  /// `nil` when the block does not begin with a heading.
  let title: String?
  let body: String

  init(block: String) {
    let lines = block.split(separator: "\n", omittingEmptySubsequences: false).drop { $0.allSatisfy(\.isWhitespace) }
    if let first = lines.first, first.hasPrefix("# ") {
      title = first.dropFirst(2).trimmingCharacters(in: .whitespaces)
      body = lines.dropFirst().joined(separator: "\n").trimmingCharacters(in: .newlines)
    } else {
      title = nil
      body = lines.joined(separator: "\n").trimmingCharacters(in: .newlines)
    }
  }
}

/// A part of a reply drawn on its own, the same as on the Mac: words stay in the bubble, a document becomes a
/// document card, and links on lines of their own become link cards.
enum ReplyPiece: Equatable {
  case words(String)
  case document(ReplyDocument)
  case links([URL])

  static let documentMark = "loci-doc"

  static func pieces(in reply: String) -> [ReplyPiece] {
    var pieces: [ReplyPiece] = []
    var words: [Substring] = []
    var links: [URL] = []
    var document: [Substring]?
    var fence: Substring?

    func flushWords() {
      let text = words.joined(separator: "\n").trimmingCharacters(in: .newlines)
      if !text.allSatisfy(\.isWhitespace) { pieces.append(.words(text)) }
      words = []
    }
    func flushLinks() {
      if !links.isEmpty { pieces.append(.links(links)) }
      links = []
    }

    for line in reply.split(separator: "\n", omittingEmptySubsequences: false) {
      let trimmed = line.trimmingCharacters(in: .whitespaces)
      if document != nil {
        if trimmed.hasPrefix("```") && trimmed.allSatisfy({ $0 == "`" }) {
          pieces.append(.document(ReplyDocument(block: (document ?? []).joined(separator: "\n"))))
          document = nil
        } else {
          document?.append(line)
        }
        continue
      }
      if let open = fence {
        if trimmed == String(open) { fence = nil }
        words.append(line)
        continue
      }
      if trimmed.isEmpty {
        if links.isEmpty { words.append(line) }
        continue
      }
      if let url = link(on: trimmed) {
        if links.isEmpty { flushWords() }
        links.append(url)
        continue
      }
      flushLinks()
      if trimmed.hasPrefix("```") {
        let marks = trimmed.prefix { $0 == "`" }
        if trimmed.dropFirst(marks.count).trimmingCharacters(in: .whitespaces).lowercased() == documentMark {
          flushWords()
          document = []
          continue
        }
        fence = marks
      }
      words.append(line)
    }
    flushLinks()
    flushWords()
    if let document { pieces.append(.document(ReplyDocument(block: document.joined(separator: "\n")))) }
    return pieces
  }

  /// The address a line holds and nothing else: bare, in angle brackets, or as the one Markdown link.
  static func link(on text: String) -> URL? {
    guard text.hasPrefix("http") || text.hasPrefix("<http") || text.hasPrefix("["), text.contains("://") else {
      return nil
    }
    let address: Substring
    if let match = text.wholeMatch(of: /\[[^\]]*\]\(<?(https?:\/\/[^\s)>]+)>?\)/) {
      address = match.output.1
    } else if let match = text.wholeMatch(of: /<?(https?:\/\/[^\s<>]+)>?/) {
      address = match.output.1
    } else {
      return nil
    }
    guard let url = URL(string: String(address)), url.host() != nil else { return nil }
    return url
  }
}
