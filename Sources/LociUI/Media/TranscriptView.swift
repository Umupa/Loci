import LociModel
import SwiftUI

/// What the transcript draws for each sentence and between them.
struct TranscriptLayout {
  enum Line: Identifiable {
    /// A chapter beginning, with its time.
    case chapter(Outline.Chapter)
    case sentence(Int)

    var id: String {
      switch self {
      case .chapter(let chapter): "c\(chapter.start.roundedMilliseconds)"
      case .sentence(let index): "s\(index)"
      }
    }
  }

  /// A chapter goes before the first sentence at or after its start; chapters with no sentence of their own
  /// in the transcript, such as before recognition has reached them, are left out.
  static func lines(_ segments: [Transcript.Segment], chapters: [Outline.Chapter]) -> [Line] {
    var lines: [Line] = []
    var pending = chapters[...]
    for (index, segment) in segments.enumerated() {
      var begun: Outline.Chapter?
      while let chapter = pending.first, chapter.start <= segment.start {
        begun = chapter
        pending = pending.dropFirst()
      }
      if let begun { lines.append(.chapter(begun)) }
      lines.append(.sentence(index))
    }
    return lines
  }
}

/// The transcript beside a player. The sentence playing is washed in amber and kept in view until the reader
/// scrolls; sentences in a key point carry an amber bar; highlighted words are underlined. A click
/// plays from a sentence; a drag across sentences chooses them for a highlight or a question.
struct TranscriptView: View {
  let transcript: ReadableTranscript
  let chapters: [Outline.Chapter]
  let keyPoints: [Range<Duration>]
  let notes: [Note]
  let mode: SubtitleMode
  let order: SubtitleStyle.BilingualOrder
  let playing: Int?
  /// Still being recognized: the last sentence may change, and more come.
  var growing = false
  @Binding var follow: TranscriptFollow
  @Binding var chosen: ClosedRange<Int>?
  @Binding var searching: Bool
  let actions: PassageActions
  let play: (Int) -> Void
  @State private var framesBox = SentenceFramesBox()
  @State private var dragStart: Int?
  @State private var position = ScrollPosition(idType: String.self)
  @State private var visibleBox = ScrollRectBox()
  @State private var playingPlace = PlayingPlace.inView
  @State private var barSize = CGSize(width: 44, height: 36)
  @State private var chosenRects: [CGRect] = []
  @State private var query = ""
  @State private var matchCursor = 0
  @State private var track = ScrollTrack()
  @State private var cachedLines = Remembered<LinesInput, [TranscriptLayout.Line]> { input in
    TranscriptLayout.lines(input.segments, chapters: input.chapters)
  }
  @State private var cachedNoted = Remembered<NotedInput, Set<Int>> { input in
    var found: Set<Int> = []
    guard !input.notes.isEmpty else { return found }
    for (index, segment) in input.segments.enumerated() where input.notes.contains(where: { $0.covers(segment) }) {
      found.insert(index)
    }
    return found
  }
  @State private var cachedPicked = Remembered<PickedInput, Set<Int>> { input in
    var found: Set<Int> = []
    guard !input.keyPoints.isEmpty else { return found }
    for (index, segment) in input.segments.enumerated()
    where input.keyPoints.contains(where: { $0.contains(segment.start) }) {
      found.insert(index)
    }
    return found
  }

  private struct LinesInput: Equatable {
    let segments: [Transcript.Segment]
    let chapters: [Outline.Chapter]
  }

  private struct NotedInput: Equatable {
    let segments: [Transcript.Segment]
    let notes: [Note]
  }

  private struct PickedInput: Equatable {
    let segments: [Transcript.Segment]
    let keyPoints: [Range<Duration>]
  }

  var body: some View {
    let lines = cachedLines(LinesInput(segments: transcript.segments, chapters: chapters))
    let notedSet = cachedNoted(NotedInput(segments: transcript.segments, notes: notes))
    let pickedSet = cachedPicked(PickedInput(segments: transcript.segments, keyPoints: keyPoints))
    let matches = searching ? TranscriptSearch.matches(in: transcript, query: query) : []
    let activeMatch = matches.isEmpty ? nil : matches[min(matchCursor, matches.count - 1)]
    let activeQuery = searching ? query : ""
    ScrollView {
      LazyVStack(alignment: .leading, spacing: 0) {
        ForEach(lines) { line in
          view(of: line, notedSet: notedSet, pickedSet: pickedSet, query: activeQuery, activeMatch: activeMatch)
            .id(line.id)
        }
        if growing { GhostLines() }
      }
      .padding(.top, searching ? 48 : 8)
      .padding(.horizontal, 10)
      .padding(.bottom, 90)
      .overlay(alignment: .topLeading) { passageBar }
      .coordinateSpace(.named(Self.space))
      .gesture(choosing)
    }
    .scrollPosition($position, anchor: .top)
    .scrollIndicators(.never)
    .mask {
      VStack(spacing: 0) {
        LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: 14)
        Color.black
      }
    }
    .onScrollPhaseChange { _, phase in
      if phase == .interacting { follow.scrolledByHand() }
    }
    .scrollTracked(by: track)
    .overlay(alignment: .trailing) {
      ScrollRail(
        track: track, insets: EdgeInsets(top: searching ? 48 : Spacing.xs, leading: 0, bottom: Spacing.s, trailing: 0)
      ) {
        follow.scrolledByHand()
        position.scrollTo(y: $0)
      }
    }
    .onChange(of: playing, initial: true) {
      keepInView()
      placePlaying()
    }
    .onChange(of: follow) {
      keepInView()
      placePlaying()
    }
    .onChange(of: transcript.segments.count) { if growing { keepInView() } }
    .onChange(of: query) { _, _ in
      matchCursor = 0
      scrollToMatch(matches: TranscriptSearch.matches(in: transcript, query: query))
    }
    .onChange(of: searching) { _, open in
      if !open {
        query = ""
        matchCursor = 0
      }
    }
    .onScrollGeometryChange(for: CGRect.self, of: { Self.coarse($0.visibleRect) }) { _, rect in
      visibleBox.rect = rect
      placePlaying()
    }
    .onPreferenceChange(SentenceFrames.self) { found in
      framesBox.frames = found
      refreshChosenRects()
      placePlaying()
    }
    .onChange(of: chosen) { refreshChosenRects() }
    .overlay(alignment: .top) {
      if searching {
        TranscriptSearchBar(
          query: $query, matchCount: matches.count, currentMatch: min(matchCursor, max(matches.count - 1, 0)),
          previous: { stepMatch(-1, in: matches) }, next: { stepMatch(1, in: matches) },
          close: { searching = false }
        )
        .padding(.horizontal, Spacing.s)
        .padding(.top, Spacing.xs)
        .transition(.move(edge: .top).combined(with: .opacity))
      }
    }
    .overlay(alignment: playingPlace == .above ? .top : .bottom) {
      if !follow.following, playing != nil, playingPlace != .inView {
        BackToPlaying(place: playingPlace) { follow.resume() }
          .padding(.top, searching ? 56 : Spacing.m)
          .padding(.bottom, growing ? 76 : Spacing.m)
          .transition(.opacity)
      }
    }
    .onExitCommand {
      if searching {
        searching = false
      } else if chosen != nil {
        chosen = nil
      }
    }
  }

  private static let space = "transcript"

  private func stepMatch(_ delta: Int, in matches: [Int]) {
    guard !matches.isEmpty else { return }
    matchCursor = (matchCursor + delta + matches.count) % matches.count
    scrollToMatch(matches: matches)
  }

  private func scrollToMatch(matches: [Int]) {
    guard !matches.isEmpty else { return }
    let index = matches[min(matchCursor, matches.count - 1)]
    follow.scrolledByHand()
    position.scrollTo(id: TranscriptLayout.Line.sentence(index).id, anchor: UnitPoint(x: 0, y: 0.25))
  }

  private func keepInView() {
    let visible = visibleBox.rect
    let frames = framesBox.frames
    guard follow.following, visible.height > 0, !frames.isEmpty else { return }
    if growing {
      position.scrollTo(edge: .bottom)
    } else if let playing {
      if let frame = frames[playing], frame.minY >= visible.minY,
        frame.maxY <= visible.maxY - Self.coveredBelow
      {
        return
      }
      position.scrollTo(id: TranscriptLayout.Line.sentence(playing).id, anchor: UnitPoint(x: 0, y: 0.04))
    }
  }

  private static let coveredBelow: CGFloat = 90

  /// Works out where the sentence playing is, while the reader is away from it.
  private func placePlaying() {
    guard !follow.following, let playing else { return }
    let frames = framesBox.frames
    let laidOut = frames.keys.min().flatMap { low in frames.keys.max().map { low...$0 } }
    let place = PlayingPlace.of(frames[playing], visible: visibleBox.rect, playing: playing, laidOut: laidOut)
    if place != playingPlace { playingPlace = place }
  }

  private func refreshChosenRects() {
    guard let chosen, let first = framesBox.frames[chosen.lowerBound], let last = framesBox.frames[chosen.upperBound]
    else {
      if !chosenRects.isEmpty { chosenRects = [] }
      return
    }
    let next = [first, last]
    if chosenRects != next { chosenRects = next }
  }

  @ViewBuilder private var passageBar: some View {
    if let chosen, dragStart == nil, chosenRects.count == 2 {
      let first = chosenRects[0]
      let last = chosenRects[1]
      let visible = visibleBox.rect
      let insetRect = CGRect(
        x: Size.timeColumn + Spacing.xs, y: first.minY, width: max(first.width - Size.timeColumn, 40),
        height: first.height)
      let lastRect = CGRect(
        x: Size.timeColumn + Spacing.xs, y: last.minY, width: max(last.width - Size.timeColumn, 40),
        height: last.height)
      let bounds =
        visible.width > 0
        ? CGRect(
          x: 10, y: max(visible.minY + (searching ? 48 : 8), 0), width: max(visible.width - 20, 120),
          height: visible.height)
        : CGRect(x: 10, y: 0, width: Size.mediaPanel - 20, height: 10000)
      let placement = PassagePopover.frame(of: barSize, over: [insetRect, lastRect], within: bounds)
      PassageBar(
        actions: actions, mode: .selection(NSRange(location: chosen.lowerBound, length: chosen.count)), typing: {},
        done: { self.chosen = nil }
      )
      .onGeometryChange(for: CGSize.self, of: \.size) { barSize = $0 }
      .background(
        RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(Palette.floating)
          .shadow(color: .black.opacity(0.18), radius: 18, y: 12)
      )
      .offset(x: placement.minX, y: placement.minY)
      .zIndex(5)
    }
  }

  nonisolated private static func coarse(_ rect: CGRect) -> CGRect {
    CGRect(x: rect.minX, y: (rect.minY / 16).rounded() * 16, width: rect.width, height: rect.height)
  }

  @ViewBuilder private func view(
    of line: TranscriptLayout.Line, notedSet: Set<Int>, pickedSet: Set<Int>, query: String, activeMatch: Int?
  ) -> some View {
    switch line {
    case .chapter(let chapter):
      HStack(alignment: .firstTextBaseline, spacing: Spacing.xxs) {
        Text(verbatim: MediaTime.text(chapter.start)).font(Typography.figures).foregroundStyle(Palette.inkMuted)
          .frame(width: Size.timeColumn, alignment: .leading)
        Text(serif: chapter.title, Typography.chapterTitle).foregroundStyle(Palette.ink)
      }
      .padding(.top, 18)
      .padding(.bottom, Spacing.xxs)
      .padding(.leading, Spacing.xs)
      .padding(.trailing, 10)
    case .sentence(let index):
      let segment = transcript.segments[index]
      SentenceRow(
        index: index, timeText: MediaTime.text(segment.start),
        lines: transcript.lines(index, mode: mode, order: order), now: index == playing,
        picked: pickedSet.contains(index), isChosen: chosen?.contains(index) == true,
        noted: notedSet.contains(index), partial: growing && index == transcript.segments.count - 1,
        query: query, isActiveMatch: activeMatch == index, space: Self.space
      ) {
        chosen = nil
        follow.resume()
        play(index)
      }
      .equatable()
    }
  }

  private var choosing: some Gesture {
    DragGesture(minimumDistance: 6, coordinateSpace: .named(Self.space))
      .onChanged { drag in
        guard let start = dragStart ?? sentence(at: drag.startLocation) else { return }
        dragStart = start
        let end = sentence(at: drag.location) ?? start
        chosen = min(start, end)...max(start, end)
      }
      .onEnded { _ in dragStart = nil }
  }

  private func sentence(at point: CGPoint) -> Int? {
    framesBox.frames.first { $0.value.minY <= point.y && point.y <= $0.value.maxY }?.key
  }
}
