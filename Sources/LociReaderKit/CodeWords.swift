import Foundation
import HighlightSwift

/// What each word of a code block is, from HighlightSwift's grammars, for a reader to color by its own tones.
public enum CodeWord: Hashable, Sendable {
  case keyword, string, number, name, comment

  /// Built once; grammars load lazily, one language at a time.
  private static let highlighter = try? Highlighter.allLanguages()

  /// Ranges in `code`, in UTF-16 units, with what is there. A block with no language, or one HighlightSwift
  /// does not know, has none.
  public static func words(in code: String, language: String?) -> [(NSRange, CodeWord)] {
    guard let language = language?.lowercased(), !language.isEmpty, let highlighter,
      let result = try? highlighter.highlight(code, language: language)
    else { return [] }
    let utf16 = code.utf16
    var cursor = code.startIndex
    var utf16Offset = 0
    var words: [(NSRange, CodeWord)] = []
    words.reserveCapacity(result.tokens.count)
    for token in result.tokens {
      guard let word = CodeWord(token.kind) else { continue }
      let start = token.range.lowerBound
      let end = token.range.upperBound
      if start >= cursor {
        utf16Offset += utf16.distance(from: cursor, to: start)
      } else {
        utf16Offset -= utf16.distance(from: start, to: cursor)
      }
      let location = utf16Offset
      let length = utf16.distance(from: start, to: end)
      utf16Offset = location + length
      cursor = end
      words.append((NSRange(location: location, length: length), word))
    }
    return words
  }

  /// Some kinds are scopes around other words, such as a whole function header; those stay uncolored so
  /// only the words inside are colored.
  init?(_ kind: TokenKind) {
    switch kind {
    case .keyword, .meta, .tag: self = .keyword
    case .string, .regexp, .symbol: self = .string
    case .number, .literal: self = .number
    case .type, .title, .builtIn, .attribute: self = .name
    case .comment: self = .comment
    default: return nil
    }
  }
}
