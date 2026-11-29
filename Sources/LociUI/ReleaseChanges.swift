import Foundation
import LociModel
import SwiftUI

/// The changes in each version between the one running and the new one, newest first, on a card that scrolls
/// once it is taller than `tallest`. Each change is a bulleted line whose lead, up to its colon, is in bold.
struct ReleaseChanges: View {
  let notes: [ReleaseNotes]
  static let tallest: CGFloat = 340
  static let inset = Spacing.m
  @State private var height: CGFloat = 0

  var body: some View {
    ScrollView {
      Rows(notes: notes)
        .padding(Self.inset)
        .onGeometryChange(for: CGFloat.self) {
          $0.size.height
        } action: {
          height = $0
        }
    }
    .scrollEdgeEffectStyle(.soft, for: .vertical)
    .frame(height: min(height, Self.tallest))
    .background(Palette.fill, in: RoundedRectangle(cornerRadius: Radius.group, style: .continuous))
  }

  struct Rows: View {
    let notes: [ReleaseNotes]

    var body: some View {
      VStack(alignment: .leading, spacing: Spacing.m) {
        ForEach(notes, id: \.version) { note in
          VStack(alignment: .leading, spacing: Spacing.xs) {
            if notes.count > 1 {
              Text(note.version.description)
                .font(Typography.sectionLabel.monospacedDigit())
                .foregroundStyle(Palette.inkMuted)
            }
            ForEach(Array(note.changes.enumerated()), id: \.offset) { _, change in
              Change(text: ReleaseChanges.inline(change))
            }
          }
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .textSelection(.enabled)
    }
  }

  private struct Change: View {
    let text: AttributedString

    var body: some View {
      HStack(alignment: .firstTextBaseline, spacing: Spacing.xs) {
        Circle()
          .fill(Palette.inkFaint)
          .frame(width: 4, height: 4)
          .alignmentGuide(.firstTextBaseline) { $0[.bottom] + 4 }
        Text(text)
          .font(Typography.body)
          .lineSpacing(3)
          .fixedSize(horizontal: false, vertical: true)
      }
    }
  }

  /// A change's inline Markdown, such as `code` and bold, or the words as written when it does not parse; a
  /// short lead ending in a colon is in bold.
  static func inline(_ change: String) -> AttributedString {
    let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
    var text = (try? AttributedString(markdown: change, options: options)) ?? AttributedString(change)
    if let lead = lead(of: text) { text[lead].font = Typography.bodyEmphasis }
    return text
  }

  /// The words before the first colon, when they are a short phrase with no sentence break of their own.
  static func lead(of text: AttributedString) -> Range<AttributedString.Index>? {
    let characters = text.characters
    guard let colon = characters.firstIndex(where: { $0 == "：" || $0 == ":" }) else { return nil }
    let words = characters[characters.startIndex..<colon]
    guard (2...24).contains(words.count), !words.contains(where: { "，。；,.;！？!?".contains($0) }) else { return nil }
    return text.startIndex..<text.characters.index(after: colon)
  }
}
