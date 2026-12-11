import LociModel
import LociReaderKit
import SwiftUI

/// What an episode's page shows and what it can do.
struct EpisodeModel {
  let item: Item
  let player: Player
  let length: Duration
  let timeline: Timeline
  let onlyKeyPoints: Binding<Bool>?
  let transcript: ReadableTranscript?
  let chapters: [Outline.Chapter]
  let notes: [Note]
  let mode: Binding<SubtitleMode>
  let state: EpisodeState
  let actions: (ReadableTranscript) -> PassageActions
  let toggle: () -> Void
  let play: (Duration) -> Void
  let fix: (JobLine.Fix) -> Void
}

/// A podcast episode: the head with a small cover and the play button, full-width progress controls, the
/// chapters, then the transcript in paragraphs of talk. The sentence playing is washed in amber and kept in
/// view until the reader scrolls; a click plays from a sentence; a drag across sentences chooses them for a
/// highlight or a question. Without a transcript the page offers to recognize one, shows recognition growing
/// it, or says what stopped it.
struct EpisodePage: View {
  @Environment(\.host) private var host
  @Environment(\.showFailure) private var showFailure
  @Environment(\.reducesMotion) private var reduceMotion
  @Environment(\.changesAllowed) private var changesAllowed
  @Environment(\.nowPlaying) private var nowPlaying
  let model: EpisodeModel
  @Binding var follow: TranscriptFollow
  @Binding var chosen: ClosedRange<Int>?
  @State private var lines: [Int: [CGRect]] = [:]
  @State private var visibleBox = ScrollRectBox()
  @State private var cachedParagraphs = Remembered<ParagraphInput, [TranscriptParagraph]> { input in
    TranscriptParagraph.of(input.segments, chapters: input.chapters)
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
    let segments: [Transcript.Segment]
    let chapters: [Outline.Chapter]
  }

  private struct NotedInput: Equatable {
    let segments: [Transcript.Segment]
    let notes: [Note]
  }

  private static var space: String { "episode" }

  var body: some View {
    let paragraphs =
      model.transcript.map { cachedParagraphs(ParagraphInput(segments: $0.segments, chapters: model.chapters)) } ?? []
    let playing = playingSentence
    ScrollView {
      VStack(alignment: .leading, spacing: 0) {
        VStack(alignment: .leading, spacing: Spacing.m) {
          EpisodeHead(
            item: model.item, length: model.length, playing: model.player.playing, canPlay: model.player.canPlay,
            language: model.state.language, mode: model.mode, toggle: model.toggle,
            translate: { run(TranslateTranscript(item: model.item.id)) })
          EpisodeControls(player: model.player, timeline: model.timeline, onlyKeyPoints: model.onlyKeyPoints)
        }
        .onGeometryChange(for: CGFloat.self, of: \.size.height) { controlsHeight = $0 }
        if !model.chapters.isEmpty {
          EpisodeChapters(
            chapters: model.chapters, current: model.chapters.last { $0.start <= model.player.time },
            moving: model.player.playing, play: model.play
          )
          .padding(.top, Spacing.l)
          .padding(.horizontal, -Spacing.xs)
        }
        RecognitionRule(progress: recognizing).padding(.vertical, Spacing.l)
        main(paragraphs: paragraphs, playing: playing)
      }
      .frame(maxWidth: Size.episodeColumn)
      .padding(.horizontal, Spacing.xl)
      .padding(.top, 60)
      .padding(.bottom, Spacing.xxl)
      .frame(maxWidth: .infinity)
      .overlay(alignment: .topLeading) { passageBar }
      .coordinateSpace(.named(Self.space))
    }
    .scrollPosition($position)
    .scrollIndicators(.never)
    .onScrollPhaseChange { _, phase in
      if phase == .interacting { follow.scrolledByHand() }
    }
    .onScrollGeometryChange(for: CGRect.self, of: { $0.visibleRect.integral }) { _, rect in
      visibleBox.rect = rect
    }
    .onScrollGeometryChange(for: Bool.self) {
      guard controlsHeight > 0 else { return true }
      return $0.contentOffset.y + $0.contentInsets.top <= max(60 + controlsHeight - 28, 1)
    } action: { _, shown in
      controlsVisible = shown
    }
    .onPreferenceChange(SentenceLines.self) { found in
      lines = found
      keepInView(paragraphs)
    }
    .onChange(of: playing) { keepInView(paragraphs) }
    .onChange(of: follow) { keepInView(paragraphs) }
    .onChange(of: model.player.playing) { keepInView(paragraphs) }
    .onAppear { nowPlaying?.setEpisodeControlsVisible(controlsVisible, for: model.item.id) }
    .onChange(of: controlsVisible) { nowPlaying?.setEpisodeControlsVisible(controlsVisible, for: model.item.id) }
    .onChange(of: model.item.id) { old, new in
      nowPlaying?.setEpisodeControlsVisible(false, for: old)
      controlsVisible = true
      nowPlaying?.setEpisodeControlsVisible(true, for: new)
    }
    .onDisappear { nowPlaying?.setEpisodeControlsVisible(false, for: model.item.id) }
    .overlay(alignment: .bottom) {
      if !follow.following, playing != nil {
        BackToPlaying { follow.resume() }.padding(.bottom, Spacing.m).transition(.opacity)
      }
    }
    .animation(reduceMotion ? nil : Motion.quick, value: follow.following)
  }

  /// How far recognition has got, while it runs.
  private var recognizing: Fraction? {
    if case .growing(let progress) = model.state.body { progress } else { nil }
  }

  @ViewBuilder private func main(paragraphs: [TranscriptParagraph], playing: Int?) -> some View {
    switch model.state.body {
    case .offer:
      RecognitionOffer(spokenIn: model.item.language) { run(RecognizeTranscript(item: model.item.id, language: $0)) }
    case .stopped(let fix, let problem, _):
      EpisodeTrouble(fix: fix, problem: problem, act: model.fix)
        .padding(.bottom, model.transcript == nil ? 0 : Spacing.l)
        .transition(.opacity)
      if let transcript = model.transcript { transcriptView(transcript, paragraphs: paragraphs, playing: playing) }
    case .growing:
      if let transcript = model.transcript {
        transcriptView(transcript, paragraphs: paragraphs, playing: playing)
      } else {
        GrowingLines()
      }
    case .transcript:
      if let transcript = model.transcript { transcriptView(transcript, paragraphs: paragraphs, playing: playing) }
    }
  }

  /// Sends nothing while the Mac behind the window cannot take changes, whichever control asked.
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

  private var playingSentence: Int? {
    model.transcript.flatMap { TranscriptFollow.playing(in: $0.segments, at: model.player.time) }
  }

  private func transcriptView(
    _ transcript: ReadableTranscript, paragraphs: [TranscriptParagraph], playing: Int?
  ) -> some View {
    let allNoted = cachedNoted(NotedInput(segments: transcript.segments, notes: model.notes))
    return LazyVStack(alignment: .leading, spacing: Spacing.l) {
      ForEach(paragraphs) { paragraph in
        EpisodeParagraph(
          paragraph: paragraph, sentences: words(of: paragraph, in: transcript),
          translation: model.mode.wrappedValue == .both ? paragraph.translation(in: transcript) : nil,
          speaker: paragraph.speaker.map {
            SpeakerName(item: model.item.id, number: $0, name: transcript.transcript.name(ofSpeaker: $0))
          },
          playing: playing.flatMap { paragraph.sentences.contains($0) ? $0 : nil },
          chosen: chosen, noted: noted(paragraph, in: allNoted), space: Self.space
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
      guard let index = sentence(at: point) else { return }
      chosen = nil
      follow.resume()
      model.play(transcript.segments[index].start)
    }
  }

  /// The words each sentence shows: the translation alone when only it shows and there is one.
  private func words(of paragraph: TranscriptParagraph, in transcript: ReadableTranscript) -> [(
    index: Int, text: String
  )] {
    paragraph.sentences.map { index in
      let text =
        model.mode.wrappedValue == .translation
        ? transcript.translated(index) ?? transcript.segments[index].text : transcript.segments[index].text
      return (index, text)
    }
  }

  private func noted(_ paragraph: TranscriptParagraph, in allNoted: Set<Int>) -> Set<Int> {
    guard !allNoted.isEmpty else { return [] }
    return Set(paragraph.sentences.filter { allNoted.contains($0) })
  }

  private static func id(of paragraph: TranscriptParagraph) -> String { "p\(paragraph.id)" }

  @ViewBuilder private var passageBar: some View {
    if let chosen, dragStart == nil, let transcript = model.transcript,
      let end = Self.union(lines[chosen.upperBound])
    {
      PassageBar(
        actions: model.actions(transcript),
        mode: .selection(NSRange(location: chosen.lowerBound, length: chosen.count)),
        typing: {},
        done: { self.chosen = nil }
      )
      .background(
        RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(Palette.floating)
          .shadow(color: .black.opacity(0.18), radius: 18, y: 12)
      )
      .offset(x: end.minX, y: end.maxY + Spacing.xs)
    }
  }

  /// Following leaves the page where it is while the sentence playing is in view, and brings it a third of
  /// the way down once it leaves; a paragraph not drawn yet is brought in first.
  private func keepInView(_ paragraphs: [TranscriptParagraph]) {
    let visible = visibleBox.rect
    guard follow.following, model.player.playing, visible.height > 0, let playing = playingSentence else { return }
    let move = reduceMotion ? nil : Motion.standard
    if let frame = Self.union(lines[playing]) {
      guard frame.minY < visible.minY + Spacing.xxl || frame.maxY > visible.maxY - Self.coveredBelow else { return }
      withAnimation(move) { position.scrollTo(y: max(frame.minY - visible.height / 3, 0)) }
    } else if let paragraph = paragraphs.first(where: { $0.sentences.contains(playing) }) {
      withAnimation(move) { position.scrollTo(id: Self.id(of: paragraph), anchor: .top) }
    }
  }

  /// The foot of the page under «back to playing».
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
    lines.first { $0.value.contains { $0.insetBy(dx: -2, dy: -3).contains(point) } }?.key
  }
}
