import LociGlance
import LociReaderKit
import SwiftUI
import Textual

/// The companion's Markdown as the phone sets it: headings in the serif, ordered lists numbered in amber, code on
/// a block of paper that scrolls sideways within itself, quotes behind
/// an amber rule, tables with one line under their header, and formulas typeset. It is drawn a piece at a time,
/// so while a reply streams only its last heading or paragraph is laid out again.
struct ReplyWords: View {
  let markdown: String
  var size: CGFloat = 17

  var body: some View {
    let chunks = ReplyChunks(DisplayMath.fenced(markdown)).chunks
    VStack(alignment: .leading, spacing: 0) {
      ForEach(chunks.indices, id: \.self) { index in
        let chunk = chunks[index]
        ReplyWordsChunk(markdown: chunk.markdown, size: size)
          .frame(maxWidth: chunk.isFormula ? .infinity : nil, alignment: chunk.isFormula ? .center : .leading)
          .padding(.top, index == 0 ? 0 : Self.gap(above: chunk.opening, size: size))
      }
    }
  }

  /// The room Textual leaves above a block of each kind, which a piece drawn on its own does not get.
  static func gap(above opening: ReplyChunks.Opening, size: CGFloat) -> CGFloat {
    switch opening {
    case .heading: PhoneHeading.above * PhoneHeading.scale * size
    case .code: 0.7 * size
    case .other: 0.8 * size
    }
  }
}

/// One piece of a reply, laid out again only when its own words change.
private struct ReplyWordsChunk: View, Equatable {
  let markdown: String
  let size: CGFloat

  var body: some View {
    StructuredText(markdown: markdown, syntaxExtensions: [.math])
      .font(.system(size: size))
      .foregroundStyle(Ink.ink)
      .textual.overflowMode(.wrap)
      .textual.headingStyle(PhoneHeading())
      .textual.orderedListMarker(AmberNumber())
      .textual.codeBlockStyle(PaperCode())
      .textual.blockQuoteStyle(AmberQuote())
      .textual.tableStyle(HeaderRuleTable())
      .textual.thematicBreakStyle(HairlineBreak())
      .textual.structuredTextStyle(.default)
      .textual.textSelection(.enabled)
  }
}

private struct PhoneHeading: StructuredText.HeadingStyle {
  static let scale: CGFloat = 20 / 17
  static let above: CGFloat = 0.3

  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .fontDesign(.serif)
      .fontWeight(.semibold)
      .textual.fontScale(Self.scale)
      .textual.blockSpacing(.fontScaled(top: Self.above, bottom: 0.4))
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

/// Code on a block of paper, set at 13 points and never wrapped, so a diagram drawn in characters keeps its
/// shape. A line wider than the block scrolls sideways inside it; outside it the finger still turns the pages.
private struct PaperCode: StructuredText.CodeBlockStyle {
  static let scale: CGFloat = 13 / 17

  func makeBody(configuration: Configuration) -> some View {
    Overflow {
      configuration.label
        .textual.lineSpacing(.fontScaled(0.35))
        .textual.fontScale(Self.scale)
        .monospaced()
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }
    .scrollIndicators(.hidden)
    .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
    .textual.overflowMode(.scroll)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(Ink.nest, in: .rect(cornerRadius: 12, style: .continuous))
    .textual.blockSpacing(.fontScaled(top: 0.7, bottom: 0))
  }
}

/// A quote in muted ink behind a short amber rule.
private struct AmberQuote: StructuredText.BlockQuoteStyle {
  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .foregroundStyle(Ink.inkMuted)
      .padding(.leading, 14)
      .frame(maxWidth: .infinity, alignment: .leading)
      .overlay(alignment: .leading) {
        Capsule().fill(Ink.accent).frame(width: 3).opacity(0.7)
      }
  }
}

/// A table with no lines but one under its header.
private struct HeaderRuleTable: StructuredText.TableStyle {
  func makeBody(configuration: Configuration) -> some View {
    HeaderRuled(label: configuration.label)
  }
}

private struct HeaderRuled: View {
  @Environment(\.colorScheme) private var scheme
  let label: StructuredText.TableStyleConfiguration.Label

  var body: some View {
    let rule = Ink.lineStrong.color(in: scheme)
    label
      .textual.tableCellSpacing(horizontal: 0, vertical: 0)
      .textual.blockSpacing(.fontScaled(top: 1, bottom: 1))
      .textual.tableOverlay { layout in
        Canvas { context, _ in
          guard layout.numberOfRows > 1 else { return }
          let header = layout.rowBounds(0)
          context.fill(
            Path(CGRect(x: layout.bounds.minX, y: header.maxY, width: layout.bounds.width, height: 1)),
            with: .color(rule))
        }
      }
  }
}

private struct HairlineBreak: StructuredText.ThematicBreakStyle {
  func makeBody(configuration _: Configuration) -> some View {
    Rectangle().fill(Ink.lineStrong).frame(height: 1)
      .textual.blockSpacing(.init(top: 16, bottom: 16))
  }
}
