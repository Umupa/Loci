import LociGlance
import LociModel
import SwiftUI

/// The sentence a panel starts with: muted, with what matters in full ink.
struct SentenceRow: View {
  let text: String

  var body: some View {
    BoldSpans(text).spans.reduce(Text(verbatim: "")) { sentence, span in
      Text(
        "\(sentence)\(Text(verbatim: span.text).foregroundStyle(span.bold ? Ink.ink : Ink.inkMuted).fontWeight(span.bold ? .medium : .regular))"
      )
    }
    .font(.system(size: 17))
    .lineSpacing(4)
    .padding(.horizontal, 2)
    .padding(.top, 2)
    .fixedSize(horizontal: false, vertical: true)
  }
}

/// A sentence with `**bold**` spans, split where the bold starts and ends. An unclosed `**` is kept as written.
struct BoldSpans: Equatable {
  struct Span: Equatable {
    let text: String
    let bold: Bool
  }

  let spans: [Span]

  init(_ text: String) {
    var spans: [Span] = []
    var rest = Substring(text)
    while let open = rest.range(of: "**"), let close = rest[open.upperBound...].range(of: "**") {
      if open.lowerBound > rest.startIndex { spans.append(Span(text: String(rest[..<open.lowerBound]), bold: false)) }
      spans.append(Span(text: String(rest[open.upperBound..<close.lowerBound]), bold: true))
      rest = rest[close.upperBound...]
    }
    if !rest.isEmpty { spans.append(Span(text: String(rest), bold: false)) }
    self.spans = spans
  }
}

/// Two or three cells side by side, each a label over a large value.
struct CellsRow: View {
  let cells: [PanelCell]

  var body: some View {
    HStack(alignment: .top, spacing: 10) {
      ForEach(Array(cells.enumerated()), id: \.offset) { _, cell in
        VStack(alignment: .leading, spacing: 4) {
          Text(verbatim: cell.label).font(Typeface.small).foregroundStyle(Ink.inkMuted).lineLimit(1)
          HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(verbatim: cell.value).font(cells.count > 2 ? .system(size: 24, weight: .semibold) : Typeface.figure)
              .monospacedDigit().foregroundStyle(Ink.ink).lineLimit(1).minimumScaleFactor(0.6)
            if let note = cell.note {
              Text(verbatim: note).font(.system(size: 15, weight: .medium)).foregroundStyle(Ink.inkFaint).lineLimit(1)
            }
          }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
        .frame(maxWidth: .infinity, alignment: .leading)
        .nestFace()
      }
    }
  }
}

/// One thing that matters most, in large type.
struct ProminentRow: View {
  let title: String
  let subtitle: String?

  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      Text(verbatim: title).font(.system(size: 28, weight: .semibold, design: .serif)).foregroundStyle(Ink.ink)
        .fixedSize(horizontal: false, vertical: true)
      if let subtitle {
        Text(verbatim: subtitle).font(.system(size: 15)).foregroundStyle(Ink.inkMuted)
      }
    }
    .padding(.horizontal, 2)
  }
}

/// Bars to compare a few quantities: the name, an amber bar, the value after it.
struct BarsRow: View {
  let bars: [PanelBar]

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      ForEach(Array(bars.enumerated()), id: \.offset) { _, bar in
        HStack(spacing: 10) {
          Text(verbatim: bar.name).font(.system(size: 15)).foregroundStyle(Ink.ink).lineLimit(1)
            .frame(width: 92, alignment: .leading)
          GeometryReader { proxy in
            Capsule().fill(Ink.accent)
              .frame(width: max(proxy.size.width * min(max(bar.fraction, 0), 1), 4), height: 8)
              .frame(maxHeight: .infinity)
          }
          .frame(height: 20)
          Text(verbatim: bar.value).font(Typeface.mono).foregroundStyle(Ink.inkMuted).lineLimit(1).fixedSize()
        }
      }
    }
    .padding(.horizontal, 2)
  }
}

/// A picture from the web, read through the host; tapping it opens its link.
struct PictureRow: View {
  @Environment(\.host) private var host
  @Environment(\.openURL) private var openURL
  let url: URL
  let link: URL?
  @State private var image: Image?

  var body: some View {
    Group {
      if let image {
        image.resizable().scaledToFit()
      } else {
        Rectangle().fill(Ink.nest).frame(height: 160)
      }
    }
    .frame(maxWidth: .infinity)
    .clipShape(.rect(cornerRadius: Metrics.nestCorner, style: .continuous))
    .onTapGesture { if let link, link.isWebLink { openURL(link) } }
    .task(id: url) {
      guard let data = try? await host.run(ReadWebPicture(url: url)) ?? nil else { return }
      image = Picture.image(data)
    }
  }
}
