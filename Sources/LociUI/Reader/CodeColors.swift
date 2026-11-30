import AppKit
import LociReaderKit

/// Colors for the words of a code block, by what each word is.
enum CodeColors {
  /// Ranges in `code`, in UTF-16 units, with their color. A block with no language, or one HighlightSwift
  /// does not know, stays one color.
  static func colors(of code: String, language: String?) -> [(NSRange, NSColor)] {
    CodeWord.words(in: code, language: language).map { range, word in (range, color(of: word)) }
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
