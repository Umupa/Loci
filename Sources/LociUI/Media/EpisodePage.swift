import LociModel
import LociReaderKit
import SwiftUI

/// A podcast episode: the head with a small cover and the play button, full-width progress controls, the
/// chapters, then the transcript in paragraphs of talk. The sentence playing is washed in amber and kept in
/// view until the reader scrolls; a click plays from a sentence; a drag across sentences chooses them for a
/// highlight or a question.
struct EpisodePage: View {
  @Environment(\.host) private var host
  @Environment(\.showFailure) private var showFailure
  @Environment(\.reducesMotion) private var reduceMotion
  @Environment(\.changesAllowed) private var changesAllowed
  @Environment(\.nowPlaying) private var nowPlaying
  let model: EpisodeModel
  @Binding var follow: TranscriptFollow
  @Binding var chosen: ClosedRange<Int>?
  @Binding var searching: Bool
  @State private var linesBox = SentenceLinesBox()
  @State private var visibleBox = ScrollRectBox()
  @State private var playingSentence: Int?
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
  @State private var controlsHeight: CGFloat = 0
  @State private var controlsVisible = true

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
        VStack(alignment: .leading, spacing: Spacing.m) {
          EpisodeHead(
            item: model.item, length: model.length, playing: model.player.playing, canPlay: model.player.canPlay,
            language: model.state.language, mode: model.mode, toggle: model.toggle,
            translate: { run(TranslateTranscript(item: model.item.id)) },
            pauseTranslation: model.pauseJob, resumeTranslation: model.resumeJob,
            cancelTranslation: model.cancelJob)
          EpisodeControls(player: model.player, timeline: model.timeline, onlyKeyPoints: model.onlyKeyPoints)
        }
        .onGeometryChange(for: CGFloat.self, of: \.size.height) { controlsHeight = $0 }
        if !model.chapters.isEmpty {
          EpisodeChaptersLeaf(chapters: model.chapters, player: model.player) { chapter in
            model.play(chapter.start)
            jumpToChapter(chapter, in: prepared)
          }
          .padding(.top, Spacing.l)
          .padding(.horizontal, -Spacing.xs)
        }
        RecognitionRule(progress: recognizing, pause: recognizing != nil ? model.pauseJob : nil)
          .padding(.vertical, Spacing.m)
        main(prepared: prepared)
      }
      .frame(maxWidth: Size.episodeColumn)
      .onGeometryChange(for: CGFloat.self, of: \.size.width) { columnWidth = $0 }
      .padding(.horizontal, Spacing.xl)
      .padding(.top, searching ? 76 : 60)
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
    .onScrollPhaseChange { _, phase in
      if phase == .interacting { follow.scrolledByHand() }
    }
    .onScrollGeometryChange(for: CGRect.self, of: { $0.visibleRect.integral }) { _, rect in
      visibleBox.rect = rect
    }
    .onScrollGeometryChange(for: CGFloat.self, of: { $0.contentOffset.y + $0.contentInsets.top }) { _, offset in
      guard controlsHeight > 0 else { return }
      let threshold = max(60 + controlsHeight - 28, 1)
      let hysteresis: CGFloat = 12
      if controlsVisible && offset > threshold + hysteresis {
        controlsVisible = false
      } else if !controlsVisible && offset < threshold - hysteresis {
        controlsVisible = true
      }
    }
    .onPreferenceChange(SentenceLines.self) { found in
      linesBox.lines = found
      refreshChosenRects()
    }
    .onChange(of: chosen) { refreshChosenRects() }
    .onChange(of: playingSentence) { keepInView(prepared) }
    .onChange(of: follow) { keepInView(prepared) }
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
    .onAppear { nowPlaying?.setEpisodeControlsVisible(controlsVisible, for: model.item.id) }
    .onChange(of: controlsVisible) { nowPlaying?.setEpisodeControlsVisible(controlsVisible, for: model.item.id) }
    .onChange(of: model.item.id) { old, new in
      nowPlaying?.setEpisodeControlsVisible(false, for: old)
      controlsVisible = true
      focusedSpeaker = nil
      nowPlaying?.setEpisodeControlsVisible(true, for: new)
    }
    .onDisappear { nowPlaying?.setEpisodeControlsVisible(false, for: model.item.id) }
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
    .overlay(alignment: .bottom) {
      if !follow.following, playingSentence != nil {
        BackToPlaying { follow.resume() }.padding(.bottom, Spacing.m).transition(.opacity)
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
          chosen: chosen, noted: noted(paragraph, in: allNoted), space: Self.space,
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

  private func jumpToChapter(_ chapter: Outline.Chapter, in prepared: [PreparedParagraph]) {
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
      let first = Self.union(linesBox.lines[chosen.lowerBound]),
      let last = Self.union(linesBox.lines[chosen.upperBound])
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
    if let frame = Self.union(linesBox.lines[playing]) {
      guard frame.minY < visible.minY + Spacing.xxl || frame.maxY > visible.maxY - Self.coveredBelow else { return }
      withAnimation(move) { position.scrollTo(y: max(frame.minY - visible.height / 3, 0)) }
    } else if let entry = prepared.first(where: { $0.paragraph.sentences.contains(playing) }) {
      withAnimation(move) { position.scrollTo(id: Self.id(of: entry.paragraph), anchor: .top) }
    }
  }

  private static var coveredBelow: CGFloat { 90 }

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
    linesBox.lines.first { $0.value.contains { $0.insetBy(dx: -2, dy: -3).contains(point) } }?.key
  }
}
