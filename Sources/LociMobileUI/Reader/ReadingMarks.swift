import Foundation
import LociModel

/// Where the person's highlights and their place in an article fall in the text the phone shows, found by words
/// as the Mac finds them.
enum ReadingMarks {
  /// Each highlight on a passage of `item` found in `text`, in UTF-16 units. A highlight whose words are gone
  /// is left out, as on the Mac.
  static func highlights(_ notes: [Note], of item: EntityID, in text: String) -> [(note: EntityID, range: NSRange)] {
    notes.compactMap { note in
      guard case .item(item, .quote(let quote)) = note.locator, let found = quote.range(in: text) else { return nil }
      return (note.id, NSRange(found, in: text))
    }
  }

  /// The highlight under a character, the latest one when they overlap.
  static func note(at offset: Int, in highlights: [(note: EntityID, range: NSRange)]) -> EntityID? {
    highlights.last { NSLocationInRange(offset, $0.range) }?.note
  }

  /// Where in `text` a saved place points, as a UTF-16 offset; `nil` when it points elsewhere or its words are
  /// gone.
  static func offset(of place: Locator?, of item: EntityID, in text: String) -> Int? {
    guard case .item(item, .quote(let quote)) = place, let found = quote.range(in: text) else { return nil }
    return NSRange(found, in: text).location
  }

  /// The place to save for a reader whose screen starts at `offset`: the line there, quoted with its context.
  static func place(at offset: Int, of item: EntityID, in text: String) -> Locator? {
    let utf16 = text.utf16
    guard offset >= 0, offset < utf16.count,
      let start = utf16.index(utf16.startIndex, offsetBy: offset, limitedBy: utf16.endIndex)
    else { return nil }
    let lineStart = text[..<start].lastIndex(of: "\n").map(text.index(after:)) ?? text.startIndex
    let rest = text[lineStart...]
    let lineEnd = rest.firstIndex(of: "\n") ?? text.endIndex
    let end = text.index(lineStart, offsetBy: 40, limitedBy: lineEnd) ?? lineEnd
    guard let quote = try? TextQuote(quoting: lineStart..<end, in: text) else { return nil }
    return .item(item, .quote(quote))
  }

  /// A highlight of `range` in `text`, as the Mac would make it.
  static func highlight(_ range: NSRange, of item: EntityID, in text: String) -> AddNote? {
    guard let found = Range(range, in: text), let quote = try? TextQuote(quoting: found, in: text) else { return nil }
    return AddNote(locator: .item(item, .quote(quote)), excerpt: String(text[found]))
  }
}
