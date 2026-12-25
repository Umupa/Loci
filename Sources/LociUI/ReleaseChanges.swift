import Foundation
import LociModel
import SwiftUI

/// The changes in each version between the one running and the new one, newest first, scrolling once they are
/// taller than `tallest`. The newest version's changes sit straight under the window's title, which names it; each
/// older one is headed by its number.
struct ReleaseChanges: View {
  let notes: [ReleaseNotes]
  static let tallest: CGFloat = 340
  @State private var height: CGFloat = 0

  var body: some View {
    ScrollView {
      Rows(notes: notes)
        .onGeometryChange(for: CGFloat.self) {
          $0.size.height
        } action: {
          height = $0
        }
    }
    .scrollEdgeEffectStyle(.soft, for: .vertical)
    .frame(height: min(height, Self.tallest))
  }

  struct Rows: View {
    let notes: [ReleaseNotes]

    var body: some View {
      VStack(alignment: .leading, spacing: Spacing.l) {
        ForEach(notes, id: \.version) { note in
          VStack(alignment: .leading, spacing: Spacing.xs) {
            if note.version != notes.first?.version {
              Text(verbatim: note.version.description)
                .font(Typography.mono)
                .foregroundStyle(Palette.inkFaint)
            }
            Lines(changes: note.changes, size: 13)
          }
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
  }

  /// One version's changes: a dash before each, its lead in ink and the words after it muted.
  struct Lines: View {
    let changes: [String]
    let size: CGFloat

    var body: some View {
      VStack(alignment: .leading, spacing: size * 0.65) {
        ForEach(Array(changes.enumerated()), id: \.offset) { _, change in
          HStack(alignment: .firstTextBaseline, spacing: size * 0.55) {
            Text(verbatim: "–")
              .foregroundStyle(Palette.inkFaint)
            Text(ReleaseChanges.inline(change, size: size))
              .lineSpacing(size * 0.3)
              .fixedSize(horizontal: false, vertical: true)
          }
          .font(.system(size: size))
        }
      }
      .textSelection(.enabled)
    }
  }

  /// A change's inline Markdown, such as `code` and bold, or the words as written when it does not parse, in
  /// muted ink; its lead is in full ink and semibold.
  static func inline(_ change: String, size: CGFloat = 13) -> AttributedString {
    let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
    var text = (try? AttributedString(markdown: change, options: options)) ?? AttributedString(change)
    text.foregroundColor = Palette.inkMuted
    if let lead = lead(of: text) {
      text[lead].foregroundColor = Palette.ink
      text[lead].font = .system(size: size, weight: .semibold)
    }
    return text
  }

  /// The bold words a change opens with, such as a short sentence that names it; for a change written without
  /// them, the words before the first colon when they are a short phrase with no sentence break of their own.
  static func lead(of text: AttributedString) -> Range<AttributedString.Index>? {
    if let bold = boldOpening(of: text) { return bold }
    let characters = text.characters
    guard let colon = characters.firstIndex(where: { $0 == "：" || $0 == ":" }) else { return nil }
    let words = characters[characters.startIndex..<colon]
    guard (2...24).contains(words.count), !words.contains(where: { "，。；,.;！？!?".contains($0) }) else { return nil }
    return text.startIndex..<text.characters.index(after: colon)
  }

  private static func boldOpening(of text: AttributedString) -> Range<AttributedString.Index>? {
    var end = text.startIndex
    for run in text.runs {
      guard run.range.lowerBound == end, run.inlinePresentationIntent?.contains(.stronglyEmphasized) == true else {
        break
      }
      end = run.range.upperBound
    }
    guard end > text.startIndex, end < text.endIndex else { return nil }
    return text.startIndex..<end
  }
}
