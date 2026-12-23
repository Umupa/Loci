import LociModel
import SwiftUI

/// One sentence row in the video transcript, isolated with `Equatable` so playback changes only redraw
/// the sentences whose state actually changed.
struct SentenceRow: View, Equatable {
  let index: Int
  let timeText: String
  let lines: [SubtitleLine]
  let now: Bool
  let picked: Bool
  let isChosen: Bool
  let noted: Bool
  let partial: Bool
  let query: String
  let isActiveMatch: Bool
  let space: String
  let tap: () -> Void

  nonisolated static func == (left: SentenceRow, right: SentenceRow) -> Bool {
    left.index == right.index && left.timeText == right.timeText && left.lines == right.lines
      && left.now == right.now && left.picked == right.picked && left.isChosen == right.isChosen
      && left.noted == right.noted && left.partial == right.partial
      && left.query == right.query && left.isActiveMatch == right.isActiveMatch
  }

  var body: some View {
    HStack(alignment: .top, spacing: Spacing.xxs) {
      Text(verbatim: timeText)
        .font(Typography.mono)
        .foregroundStyle(now ? Palette.accentInk : Palette.inkMuted)
        .padding(.top, 5)
        .frame(width: Size.timeColumn, alignment: .leading)
      VStack(alignment: .leading, spacing: 2) {
        ForEach(Array(lines.enumerated()), id: \.offset) { order, line in
          let first = order == 0
          SentenceText(text: line.text, first: first, chosen: isChosen && first, noted: noted && first, query: query)
            .foregroundStyle(first && !partial ? Palette.ink : Palette.inkMuted)
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
    .padding(.leading, Spacing.xs)
    .padding(.trailing, 10)
    .padding(.top, 6)
    .padding(.bottom, 7)
    .background(
      RoundedRectangle(cornerRadius: Radius.cover, style: .continuous)
        .fill(now ? Palette.tint : isActiveMatch ? Palette.accent.opacity(0.14) : .clear)
    )
    .overlay(alignment: .leading) {
      if picked {
        RoundedRectangle(cornerRadius: 2).fill(Palette.accent).frame(width: 2.5).padding(.vertical, Spacing.xs)
      }
    }
    .contentShape(Rectangle())
    .onTapGesture(perform: tap)
    .background(
      GeometryReader { frame in
        Color.clear.preference(key: SentenceFrames.self, value: [index: frame.frame(in: .named(space))])
      })
  }
}

/// Non-observed boxes for scroll geometry so scrolling never triggers 60-120 Hz SwiftUI body invalidations.
@MainActor
final class ScrollRectBox {
  var rect = CGRect.zero
}

@MainActor
final class SentenceFramesBox {
  var frames: [Int: CGRect] = [:]
}

/// The words of one line of a sentence: the original larger, its translation smaller; washed in amber while
/// chosen, banded along the foot of each line with a dot after when highlighted.
private struct SentenceText: View {
  let text: String
  let first: Bool
  let chosen: Bool
  let noted: Bool
  let query: String

  var body: some View {
    let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
    Group {
      if trimmed.isEmpty {
        Text(verbatim: text)
      } else {
        Text(TranscriptSearch.highlighted(text, query: trimmed))
      }
    }
    .font(first ? Typography.transcript : Typography.transcriptTranslation)
    .lineSpacing(first ? 4.5 : 4)
    .textRenderer(WordMarks(chosen: chosen, noted: noted))
  }
}

/// Draws a sentence's marks line by line, under its words.
private struct WordMarks: TextRenderer {
  let chosen: Bool
  let noted: Bool

  func draw(layout: Text.Layout, in context: inout GraphicsContext) {
    for line in layout {
      let bounds = line.typographicBounds.rect
      if chosen {
        context.fill(
          Path(roundedRect: bounds.insetBy(dx: -2, dy: -1), cornerRadius: 2), with: .color(Palette.accent.opacity(0.24))
        )
      } else if noted {
        let band = bounds.height * 0.38
        context.fill(
          Path(
            roundedRect: CGRect(x: bounds.minX, y: bounds.maxY - band, width: bounds.width, height: band),
            cornerRadius: 2),
          with: .color(Palette.mark))
      }
      context.draw(line)
    }
    if noted, !chosen, let last = layout.last?.typographicBounds.rect {
      let dot = CGRect(x: last.maxX + 3, y: last.minY + last.height * 0.2, width: 5, height: 5)
      context.fill(Path(ellipseIn: dot), with: .color(Palette.accent))
    }
  }
}

/// Faint bars after the last sentence while more is being recognized.
struct GhostLines: View {
  var body: some View {
    VStack(alignment: .leading, spacing: 9) {
      Capsule().fill(Palette.fillStrong).frame(height: 9).frame(maxWidth: .infinity).padding(.trailing, 30)
      Capsule().fill(Palette.fill).frame(height: 9).frame(width: 180)
    }
    .padding(.top, Spacing.s)
    .padding(.leading, 52)
    .padding(.trailing, 10)
  }
}

/// Brings the sentence playing back into view, once the reader has scrolled away from it.
struct BackToPlaying: View {
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      HStack(spacing: 6) {
        Image(systemName: Symbols.backToPlaying).font(.system(size: 11, weight: .semibold)).foregroundStyle(
          Palette.accent)
        Text(.loci("transcript.backToPlaying")).font(Typography.button).foregroundStyle(Palette.ink)
      }
      .padding(.leading, 11)
      .padding(.trailing, 14)
      .frame(height: 30)
      .background(Capsule().fill(Palette.floating).shadow(color: .black.opacity(0.14), radius: 12, y: 8))
      .overlay(Capsule(style: .circular).strokeBorder(Palette.lineStrong, lineWidth: Size.hairline))
    }
    .buttonStyle(PressStyle())
  }
}

struct SentenceFrames: PreferenceKey {
  static let defaultValue: [Int: CGRect] = [:]

  static func reduce(value: inout [Int: CGRect], nextValue: () -> [Int: CGRect]) {
    value.merge(nextValue()) { $1 }
  }
}

extension Note {
  /// The note was left on this sentence of a transcript.
  func covers(_ segment: Transcript.Segment) -> Bool {
    guard let span = locator.time else { return false }
    let end = span.end ?? span.start
    return segment.start < end && span.start < segment.end || span.start == segment.start
  }
}
