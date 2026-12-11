import AppKit
import LociReaderKit

/// Colors for the words of a code block, by what each word is.
@MainActor
enum CodeColors {
  private struct Key: Hashable {
    let code: String
    let language: String
  }

  private static var cache: [Key: [(NSRange, CodeWord)]] = [:]
  private static var order: [Key] = []
  private static let capacity = 256

  /// Ranges in `code`, in UTF-16 units, with their color. A block with no language, or one HighlightSwift
  /// does not know, stays one color.
  static func colors(of code: String, language: String?) -> [(NSRange, NSColor)] {
    guard let language = language?.lowercased(), !language.isEmpty else { return [] }
    let key = Key(code: code, language: language)
    let words: [(NSRange, CodeWord)]
    if let cached = cache[key] {
      words = cached
    } else {
      words = CodeWord.words(in: code, language: language)
      cache[key] = words
      order.append(key)
      if order.count > capacity {
        let evicted = order.removeFirst()
        cache.removeValue(forKey: evicted)
      }
    }
    return words.map { range, word in (range, color(of: word)) }
  }

  private static func color(of word: CodeWord) -> NSColor {
    switch word {
    case .keyword: Tones.codeKeyword
    case .string: Tones.codeString
    case .number: Tones.codeNumber
    case .name: Tones.codeName
    case .comment: Tones.inkMuted
    }
  }
}
