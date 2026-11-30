import LociGlance
import LociModel
import SwiftUI
import Textual

/// A reply of the companion's: its words in bubbles drawn by Textual, as on the Mac, and its documents and links
/// as cards between them. While it streams it grows a sentence at a time, with a breathing dot at its end.
struct ReplyMessage: View {
  let text: String
  let streaming: Bool

  var body: some View {
    let shown = ChatLayout.settled(text, streaming: streaming)
    let pieces = ReplyPiece.pieces(in: shown)
    VStack(alignment: .leading, spacing: 6) {
      ForEach(Array(pieces.enumerated()), id: \.offset) { index, piece in
        switch piece {
        case .words(let words):
          ReplyBubble(markdown: words, going: streaming && index == pieces.count - 1)
        case .document(let document):
          DocumentCard(document: document)
        case .links(let links):
          ForEach(links, id: \.self) { LinkCard(url: $0) }
        }
      }
      if streaming, !(pieces.last.map(Self.isWords) ?? false) {
        Pulse().padding(.leading, 18).padding(.vertical, 8)
      }
    }
    .padding(.trailing, 40)
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  private static func isWords(_ piece: ReplyPiece) -> Bool {
    if case .words = piece { true } else { false }
  }
}

/// Words of a reply in a bubble: Markdown with headings in the serif, lists numbered in amber, and code.
struct ReplyBubble: View {
  let markdown: String
  /// The reply is still being written here: a breathing dot follows the words.
  var going = false

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      StructuredText(markdown: markdown)
        .font(Typeface.bubble)
        .foregroundStyle(Ink.ink)
        .textual.headingStyle(SerifHeading())
        .textual.orderedListMarker(AmberNumber())
        .textual.structuredTextStyle(.default)
        .textual.textSelection(.enabled)
      if going { Pulse().padding(.top, 2) }
    }
    .padding(.horizontal, 19)
    .padding(.vertical, 14)
    .background(Ink.bubble, in: .rect(cornerRadius: Metrics.bubbleCorner, style: .continuous))
    .overlay(
      RoundedRectangle(cornerRadius: Metrics.bubbleCorner, style: .continuous)
        .strokeBorder(Ink.bubbleEdge, lineWidth: Metrics.hairline))
  }
}

private struct SerifHeading: StructuredText.HeadingStyle {
  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .font(.system(size: 20, weight: .semibold, design: .serif))
      .textual.blockSpacing(.fontScaled(top: 0.2, bottom: 0.45))
  }
}

private struct AmberNumber: StructuredText.OrderedListMarker {
  func makeBody(configuration: Configuration) -> some View {
    Text(verbatim: "\(configuration.ordinal)")
      .font(.system(size: 13, weight: .semibold, design: .monospaced))
      .foregroundStyle(Ink.accentInk)
      .frame(minWidth: 16, alignment: .leading)
  }
}
