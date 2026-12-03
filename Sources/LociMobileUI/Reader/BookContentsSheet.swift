import LociGlance
import LociModel
import LociReaderKit
import SwiftUI

/// The book's own table of contents, its levels indented, opened at the part being read, which is marked; a part
/// chosen opens there.
struct BookContentsSheet: View {
  let reader: BookReader
  let chose: (BookContents.Entry) -> Void

  var body: some View {
    let current = reader.contents.entry(reading: reader.chapter)
    ScrollViewReader { scroller in
      ScrollView {
        LazyVStack(alignment: .leading, spacing: 2) {
          ForEach(Array(reader.contents.toc.enumerated()), id: \.offset) { index, entry in
            row(entry, current: index == current)
              .id(index)
          }
        }
        .padding(.horizontal, Metrics.gutter - 6)
        .padding(.vertical, 20)
      }
      .scrollIndicators(.hidden)
      .onAppear { if let current { scroller.scrollTo(current, anchor: .center) } }
    }
  }

  private func row(_ entry: BookContents.Entry, current: Bool) -> some View {
    Button {
      chose(entry)
    } label: {
      Text(verbatim: entry.title)
        .font(entry.depth == 0 ? Typeface.line : Typeface.body)
        .foregroundStyle(current || entry.depth == 0 ? Ink.ink : Ink.inkMuted)
        .lineLimit(2)
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.leading, CGFloat(min(entry.depth, 4)) * 18)
        .padding(.vertical, 11)
        .padding(.horizontal, 12)
        .background {
          if current { RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Ink.fillStrong) }
        }
        .overlay(alignment: .leading) {
          if current { Capsule().fill(Ink.accent).frame(width: 3, height: 18).padding(.leading, 3) }
        }
        .contentShape(.rect)
    }
    .buttonStyle(.plain)
    .pointerHighlight()
  }
}
