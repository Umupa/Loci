import LociModel
import LociReaderKit
import SwiftUI

/// A podcast's transcript in paragraphs of talk. The sentence playing is washed in amber and kept in view until the
/// reader scrolls; a click plays from a sentence; a drag across sentences chooses them for a highlight.
struct EpisodeTranscript: View {
  @Environment(\.host) private var host
  @Environment(\.showFailure) private var showFailure
  @Environment(\.reducesMotion) private var reduceMotion
  @Environment(\.changesAllowed) private var changesAllowed
  let model: EpisodeModel
  @Binding var follow: TranscriptFollow
  @Binding var chosen: ClosedRange<Int>?
  @Binding var searching: Bool
  /// The chapter last chosen from the list, to bring into view.
  let jump: ChapterJump?
  /// The room over the first paragraph.
  let top: CGFloat
  @State private var lines = SentenceLines(space: Self.space)
  @State private var visibleBox = ScrollRectBox()
  @State private var playingSentence: Int?
  @State private var playingPlace = PlayingPlace.inView
  @State private var columnWidth: CGFloat = Size.episodeColumn
  @State private var barSize = CGSize(width: 44, height: 36)
  @State private var chosenRects: [CGRect] = []
  @State private var flashedParagraph: Int?
  @State private var focusedSpeaker: Int?
  @State private var query = ""
  @State private var matchCursor = 0
  @State private var cachedParagraphs = Remembered<ParagraphInput, [PreparedParagraph]> { input in
    TranscriptParagraph.of(input.transcript.segments, chapters: input.chapters).map { paragraph in
      let sentences = paragraph.sentences.map { index in
        let text =
          input.mode == .translation
          ? input.transcript.translated(index) ?? input.transcript.segments[index].text
          : input.transcript.segments[index].text
        return (index: index, text: text)
      }
      let translation = input.mode == .both ? paragraph.translation(in: input.transcript) : nil
      return PreparedParagraph(paragraph: paragraph, sentences: sentences, translation: translation)
    }
  }
  @State private var cachedNoted = Remembered<NotedInput, Set<Int>> { input in
    var found: Set<Int> = []
    guard !input.notes.isEmpty else { return found }
    for (index, segment) in input.segments.enumerated() where input.notes.contains(where: { $0.covers(segment) }) {
      found.insert(index)
    }
    return found
  }
  @State private var dragStart: Int?
  @State private var position = ScrollPosition(idType: String.self)
  @State private var track = ScrollTrack()

  private struct ParagraphInput: Equatable {
    let transcript: ReadableTranscript
    let chapters: [Outline.Chapter]
    let mode: SubtitleMode
  }

  private struct PreparedParagraph: Identifiable {
    let paragraph: TranscriptParagraph
    let sentences: [(index: Int, text: String)]
    let translation: String?
    var id: Int { paragraph.id }
  }

  private struct NotedInput: Equatable {
    let segments: [Transcript.Segment]
    let notes: [Note]
  }

  private static var space: String { "episode" }

  var body: some View {
    let prepared =
      model.transcript.map {
        cachedParagraphs(ParagraphInput(transcript: $0, chapters: model.chapters, mode: model.mode.wrappedValue))
      } ?? []
    let matches =
      searching
      ? model.transcript.map { TranscriptSearch.matches(in: $0, query: query) } ?? [] : []
    ScrollView {
      VStack(alignment: .leading, spacing: 0) {
        if let recognizing {
          RecognitionRule(progress: recognizing, pause: model.pauseJob).padding(.top, Spacing.m).padding(
            .bottom, Spacing.l)
        }
        main(prepared: prepared)
      }
      .frame(maxWidth: Size.episodeColumn)
      .onGeometryChange(for: CGFloat.self, of: \.size.width) { columnWidth = $0 }
      .padding(.horizontal, Spacing.xl)
      .padding(.top, searching ? 76 : top)
      .padding(.bottom, Spacing.xxl)
      .frame(maxWidth: .infinity)
      .overlay(alignment: .topLeading) { passageBar }
      .coordinateSpace(.named(Self.space))
    }
    .background {
      if let transcript = model.transcript {
        PlayingSentenceTracker(segments: transcript.segments, player: model.player, playing: $playingSentence)
      }
    }
    .scrollPosition($position)
    .scrollIndicators(.never)
    .scrollTracked(by: track)
    .overlay(alignment: .bottom) {
      LinearGradient(colors: [Palette.canvas.opacity(0), Palette.canvas], startPoint: .top, endPoint: .bottom)
        .frame(height: Spacing.xl)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
    .overlay(alignment: .trailing) {
      ScrollRail(
        track: track, insets: EdgeInsets(top: searching ? 76 : top, leading: 0, bottom: Spacing.l, trailing: 0)
      ) {
        follow.scrolledByHand()
        position.scrollTo(y: $0)
      }
    }
    .onScrollPhaseChange { _, phase in
      if phase == .interacting { follow.scrolledByHand() }
    }
    .onScrollGeometryChange(for: CGRect.self, of: { Self.coarse($0.visibleRect) }) { _, rect in
      visibleBox.rect = rect
      placePlaying()
    }
    .onChange(of: chosen) { refreshChosenRects() }
    .onChange(of: playingSentence) {
      keepInView(prepared)
      placePlaying()
    }
    .onChange(of: follow) {
      keepInView(prepared)
      placePlaying()
    }
    .onChange(of: model.player.playing) { keepInView(prepared) }
    .onChange(of: query) { _, _ in
      matchCursor = 0
      if let transcript = model.transcript {
        scrollToMatch(matches: TranscriptSearch.matches(in: transcript, query: query), in: prepared)
      }
    }
    .onChange(of: searching) { _, open in
      if !open {
        query = ""
        matchCursor = 0
      }
    }
    .onChange(of: jump) { _, jump in
      if let jump { show(jump.chapter, in: prepared) }
    }
    .onChange(of: model.item.id) { focusedSpeaker = nil }
    .overlay(alignment: .top) {
      if searching, model.transcript != nil {
        TranscriptSearchBar(
          query: $query, matchCount: matches.count, currentMatch: min(matchCursor, max(matches.count - 1, 0)),
          previous: { stepMatch(-1, in: matches, prepared: prepared) },
          next: { stepMatch(1, in: matches, prepared: prepared) },
          close: { searching = false }
        )
        .frame(maxWidth: 380)
        .padding(.top, Spacing.s)
        .transition(.move(edge: .top).combined(with: .opacity))
      }
    }
    .overlay(alignment: playingPlace == .above ? .top : .bottom) {
      if !follow.following, playingSentence != nil, playingPlace != .inView {
        BackToPlaying(place: playingPlace) { follow.resume() }
          .padding(.top, searching ? 76 : max(top - 34, Spacing.xxs))
          .padding(.bottom, Spacing.s)
          .transition(.opacity)
      }
    }
    .animation(reduceMotion ? nil : Motion.quick, value: follow.following)
    .onExitCommand {
      if searching {
        searching = false
      } else if chosen != nil {
        chosen = nil
      }
    }
  }

  private var recognizing: Fraction? {
    if case .growing(let progress) = model.state.body { progress } else { nil }
  }

  @ViewBuilder private func main(prepared: [PreparedParagraph]) -> some View {
    switch model.state.body {
    case .offer:
      RecognitionOffer(spokenIn: model.item.language) { run(RecognizeTranscript(item: model.item.id, language: $0)) }
    case .stopped(let fix, let problem, _):
      EpisodeTrouble(fix: fix, problem: problem, act: model.fix)
        .padding(.bottom, model.transcript == nil ? 0 : Spacing.l)
        .transition(.opacity)
      if let transcript = model.transcript { transcriptView(transcript, prepared: prepared) }
    case .growing:
      if let transcript = model.transcript {
        transcriptView(transcript, prepared: prepared)
      } else {
        GrowingLines()
      }
    case .transcript:
      if let transcript = model.transcript { transcriptView(transcript, prepared: prepared) }
    }
  }

  private func run<C: Command>(_ command: C) {
    guard changesAllowed else { return }
    Task {
      do throws(HostError) {
        _ = try await host.run(command)
      } catch {
        showFailure(error)
      }
    }
  }

  private func transcriptView(_ transcript: ReadableTranscript, prepared: [PreparedParagraph]) -> some View {
    let allNoted = cachedNoted(NotedInput(segments: transcript.segments, notes: model.notes))
    let activeQuery = searching ? query : ""
    return LazyVStack(alignment: .leading, spacing: Spacing.l) {
      ForEach(prepared) { entry in
        let paragraph = entry.paragraph
        let speakerNumber = paragraph.speaker
        EpisodeParagraph(
          paragraph: paragraph, sentences: entry.sentences, translation: entry.translation,
          speaker: speakerNumber.map { num in
            SpeakerName(
              item: model.item.id, number: num, name: transcript.transcript.name(ofSpeaker: num),
              focused: focusedSpeaker == num,
              toggleFocus: { focusedSpeaker = focusedSpeaker == num ? nil : num })
          },
          playing: playingSentence.flatMap { paragraph.sentences.contains($0) ? $0 : nil },
          chosen: chosen, noted: noted(paragraph, in: allNoted), lines: lines,
          dimmed: focusedSpeaker != nil && speakerNumber != focusedSpeaker,
          flashed: flashedParagraph == paragraph.id, query: activeQuery
        )
        .equatable()
        .id(Self.id(of: paragraph))
      }
      if case .growing = model.state.body { GrowingLines() }
    }
    .animation(reduceMotion ? nil : Motion.arrive, value: transcript.translation != nil)
    .contentShape(Rectangle())
    .gesture(choosing)
    .onTapGesture(coordinateSpace: .named(Self.space)) { point in
      guard let index = sentence(at: point) else {
        chosen = nil
        return
      }
      chosen = nil
      follow.resume()
      model.play(transcript.segments[index].start)
    }
  }

  private func show(_ chapter: Outline.Chapter, in prepared: [PreparedParagraph]) {
    guard let target = prepared.first(where: { $0.paragraph.start >= chapter.start }) else { return }
    let move = reduceMotion ? nil : Motion.standard
    withAnimation(move) { position.scrollTo(id: Self.id(of: target.paragraph), anchor: .top) }
    flashedParagraph = target.paragraph.id
    Task {
      try? await Task.sleep(for: .milliseconds(900))
      if flashedParagraph == target.paragraph.id { flashedParagraph = nil }
    }
  }

  private func stepMatch(_ delta: Int, in matches: [Int], prepared: [PreparedParagraph]) {
    guard !matches.isEmpty else { return }
    matchCursor = (matchCursor + delta + matches.count) % matches.count
    scrollToMatch(matches: matches, in: prepared)
  }

  private func scrollToMatch(matches: [Int], in prepared: [PreparedParagraph]) {
    guard !matches.isEmpty else { return }
    let index = matches[min(matchCursor, matches.count - 1)]
    guard let entry = prepared.first(where: { $0.paragraph.sentences.contains(index) }) else { return }
    follow.scrolledByHand()
    position.scrollTo(id: Self.id(of: entry.paragraph), anchor: UnitPoint(x: 0, y: 0.25))
  }

  private func noted(_ paragraph: TranscriptParagraph, in allNoted: Set<Int>) -> Set<Int> {
    guard !allNoted.isEmpty else { return [] }
    return Set(paragraph.sentences.filter { allNoted.contains($0) })
  }

  private static func id(of paragraph: TranscriptParagraph) -> String { "p\(paragraph.id)" }

  private func refreshChosenRects() {
    guard let chosen,
      let first = Self.union(lines[chosen.lowerBound]),
      let last = Self.union(lines[chosen.upperBound])
    else {
      if !chosenRects.isEmpty { chosenRects = [] }
      return
    }
    let next = [first, last]
    if chosenRects != next { chosenRects = next }
  }

  @ViewBuilder private var passageBar: some View {
    if let chosen, dragStart == nil, let transcript = model.transcript, chosenRects.count == 2 {
      let first = chosenRects[0]
      let last = chosenRects[1]
      let visible = visibleBox.rect
      let bounds = CGRect(
        x: Spacing.m, y: max(visible.minY + (searching ? 56 : 12), 0),
        width: max(visible.width > 0 ? visible.width - Spacing.m * 2 : columnWidth, 120),
        height: max(visible.height, 800))
      let placement = PassagePopover.frame(of: barSize, over: [first, last], within: bounds)
      PassageBar(
        actions: model.actions(transcript),
        mode: .selection(NSRange(location: chosen.lowerBound, length: chosen.count)),
        typing: {},
        done: { self.chosen = nil }
      )
      .onGeometryChange(for: CGSize.self, of: \.size) { barSize = $0 }
      .background(
        RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(Palette.floating)
          .shadow(color: .black.opacity(0.18), radius: 18, y: 12)
      )
      .offset(x: placement.minX, y: placement.minY)
    }
  }

  private func keepInView(_ prepared: [PreparedParagraph]) {
    let visible = visibleBox.rect
    guard follow.following, model.player.playing, visible.height > 0, let playing = playingSentence else { return }
    let move = reduceMotion ? nil : Motion.standard
    if let frame = Self.union(lines[playing]) {
      guard frame.minY < visible.minY + Spacing.xxl || frame.maxY > visible.maxY - Self.coveredBelow else { return }
      withAnimation(move) { position.scrollTo(y: max(frame.minY - visible.height / 3, 0)) }
    } else if let entry = prepared.first(where: { $0.paragraph.sentences.contains(playing) }) {
      withAnimation(move) { position.scrollTo(id: Self.id(of: entry.paragraph), anchor: .top) }
    }
  }

  /// To 16 points, as near as anything asks, so most frames of a scroll report nothing.
  nonisolated private static func coarse(_ rect: CGRect) -> CGRect {
    CGRect(x: rect.minX, y: (rect.minY / 16).rounded() * 16, width: rect.width, height: rect.height)
  }

  private static var coveredBelow: CGFloat { 60 }

  /// Works out where the sentence playing is, while the reader is away from it.
  private func placePlaying() {
    guard !follow.following, let playing = playingSentence else { return }
    let place = PlayingPlace.of(
      Self.union(lines[playing]), visible: visibleBox.rect, playing: playing, laidOut: lines.laidOut)
    if place != playingPlace { playingPlace = place }
  }

  private static func union(_ rects: [CGRect]?) -> CGRect? {
    guard let rects, let first = rects.first else { return nil }
    return rects.dropFirst().reduce(first) { $0.union($1) }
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
    lines.sentence(at: point)
  }
}
