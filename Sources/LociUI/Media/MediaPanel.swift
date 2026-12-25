import LociModel
import LociReaderKit
import SwiftUI

/// The highlights left on a video or podcast, in time order, under the thought on the whole of it; a click
/// plays from one.
struct MediaNotesPage: View {
  let item: Item
  let notes: [Note]
  let segments: [Transcript.Segment]
  var active = true
  let play: (Duration) -> Void
  @State private var selected: EntityID?
  @State private var placed: [PlacedNote] = []
  @State private var lastKey: PlacementKey?

  private struct PlacementKey: Equatable {
    let notes: [Note]
    let segmentCount: Int
  }

  private var placementKey: PlacementKey {
    PlacementKey(notes: notes, segmentCount: segments.count)
  }

  var body: some View {
    ScrollView {
      LazyVStack(alignment: .leading, spacing: Spacing.xs) {
        WholeCard(item: item, thought: notes.first(where: \.isWhole)?.thought)
        ForEach(placed) { note in
          NoteCard(
            content: .item(item.id), placed: note, selected: selected == note.id, flash: nil
          ) {
            selected = note.id
            if let time = note.note.locator.time { play(time.start) }
          }
        }
      }
      .padding(.horizontal, Spacing.s)
      .padding(.bottom, 20)
    }
    .scrollIndicators(.never)
    .onChange(of: active, initial: true) { _, isActive in
      if isActive { refreshPlaced() }
    }
    .onChange(of: placementKey) { _, _ in
      if active { refreshPlaced() }
    }
  }

  private func refreshPlaced() {
    let key = placementKey
    guard key != lastKey else { return }
    lastKey = key
    placed =
      notes
      .filter { !$0.isWhole }
      .sorted { ($0.locator.time?.start ?? .zero) < ($1.locator.time?.start ?? .zero) }
      .map { note in
        let index = note.locator.time.flatMap { TranscriptFollow.playing(in: segments, at: $0.start) } ?? 0
        return PlacedNote(note: note, range: NSRange(location: index, length: 1))
      }
  }
}

/// Where the transcript will be, before there is one.
struct TranscriptPending: View {
  let job: Job?
  let act: (JobLine.Fix) -> Void

  var body: some View {
    Group {
      switch JobLine(job) {
      case .none:
        Image(systemName: Symbols.recognizing).font(.system(size: 22, weight: .light)).foregroundStyle(Palette.inkFaint)
      case .action(let fix, let problem):
        VStack(spacing: Spacing.s) {
          ZStack {
            RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
              .fill(Palette.fillStrong)
              .frame(width: 52, height: 52)
            Image(systemName: Self.symbol(for: fix))
              .font(.system(size: 21, weight: .medium))
              .foregroundStyle(Palette.inkMuted)
          }
          Self.reason(for: fix, problem: problem)
            .font(Typography.body)
            .foregroundStyle(Palette.inkMuted)
            .multilineTextAlignment(.center)
            .frame(maxWidth: 240)
            .help(problem.map { Text(verbatim: $0.reason) } ?? Text(verbatim: ""))
          Button(action: { act(fix) }) { buttonLabel(for: fix) }
            .buttonStyle(AmberButtonStyle())
            .changesData(fix.changesData)
          if case .downloadModel(let model) = fix {
            Text(verbatim: model.sizeText)
              .font(Typography.figures)
              .foregroundStyle(Palette.inkMuted)
          }
        }
      case .working:
        JobDetail(line: JobLine(job), act: act)
      }
    }
    .padding(Spacing.l)
  }

  @ViewBuilder private func buttonLabel(for fix: JobLine.Fix) -> some View {
    if case .downloadModel = fix { Text(.loci("job.downloadModel")) } else { fix.label }
  }

  private static func symbol(for fix: JobLine.Fix) -> String {
    switch fix {
    case .downloadModel: Symbols.recognizing
    case .downloadComponent, .update: "arrow.down.circle"
    case .configureModels: Symbols.media
    case .signIn, .chooseBrowserLogin: "lock.fill"
    case .openSource: "exclamationmark.triangle"
    case .retry: "exclamationmark.circle"
    case .resume: Symbols.play
    }
  }

  private static func reason(for fix: JobLine.Fix, problem: JobLine.Problem?) -> Text {
    if let why = fix.why(problem) { return why }
    switch fix {
    case .downloadModel: return Text(.loci("episode.needsSpeechModel"))
    case .downloadComponent(let component): return Text(.loci("episode.needsComponent \(component.name)"))
    case .configureModels: return Text(.loci("episode.needsModelService"))
    case .resume: return Text(.loci("job.paused"))
    case .signIn, .update, .chooseBrowserLogin, .openSource, .retry: return Text(.loci("job.failedRecognize"))
    }
  }
}

/// Over the foot of the transcript while speech is recognized: how far along, with optional pause.
struct RecognitionCard: View {
  let progress: Fraction
  var pause: (() -> Void)? = nil

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.xs) {
      HStack(spacing: 7) {
        Image(systemName: Symbols.recognizing).font(.system(size: 12, weight: .medium)).foregroundStyle(
          Palette.Active.fill)
        Text(
          joining: Text(.loci("job.recognizing")), Text(verbatim: " · \(Int((progress.value * 100).rounded()))%")
        )
        .font(.system(size: 12, weight: .medium))
        .monospacedDigit()
        .foregroundStyle(Palette.inkMuted)
        Spacer(minLength: 0)
        if let pause {
          Button(action: pause) {
            Image(systemName: Symbols.pause)
              .font(.system(size: 10, weight: .semibold))
              .foregroundStyle(Palette.inkMuted)
              .frame(width: 22, height: 22)
              .background(Circle().fill(Palette.fillStrong))
              .contentShape(Circle())
          }
          .buttonStyle(PressStyle())
          .changesData()
          .help(Text(.loci("job.pause")))
          .accessibilityLabel(Text(.loci("job.pause")))
        }
      }
      GeometryReader { frame in Meter(share: progress.value, width: frame.size.width) }.frame(height: Size.meterHeight)
    }
    .padding(.horizontal, 14)
    .padding(.top, 11)
    .padding(.bottom, 13)
    .background(
      RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(Palette.floating)
        .shadow(color: .black.opacity(0.1), radius: 12, y: 8)
    )
    .overlay(
      RoundedRectangle(cornerRadius: Radius.card, style: .continuous).strokeBorder(
        Palette.lineStrong, lineWidth: Size.hairline))
  }
}

/// The pages of the panel beside a video or a podcast.
enum MediaTab: Hashable {
  case transcript, keyPoints, highlights

  /// An episode's transcript is its page, so its panel has no transcript.
  static func all(for item: Item) -> [(value: MediaTab, title: LocalizedStringResource)] {
    let rest: [(value: MediaTab, title: LocalizedStringResource)] = [
      (.keyPoints, .loci("panel.keyPoints")), (.highlights, .loci("panel.highlights")),
    ]
    if case .audio = item.kind { return rest }
    return [(.transcript, .loci("panel.transcript"))] + rest
  }
}

/// Keeps visited media side-panel tabs mounted so switching between transcript, key points and highlights
/// never tears down subscriptions or scroll state.
struct MediaTabContent<TranscriptContent: View>: View {
  let item: Item
  let tab: MediaTab
  let visited: Set<MediaTab>
  let player: Player
  let keyPoints: KeyPointsPage?
  let frames: KeyPointFrames
  let notes: [Note]
  let segments: [Transcript.Segment]
  let play: (Duration) -> Void
  @ViewBuilder let transcript: () -> TranscriptContent

  var body: some View {
    let shown = visited.union([tab])
    ZStack {
      if shown.contains(.transcript) {
        page(.transcript) { transcript() }
      }
      if shown.contains(.keyPoints) {
        page(.keyPoints) {
          MediaKeyPointsTab(
            item: item, player: player, page: keyPoints, frames: frames, active: tab == .keyPoints
          ) { if let span = $0.span { play(span.start) } }
        }
      }
      if shown.contains(.highlights) {
        page(.highlights) {
          MediaNotesPage(
            item: item, notes: notes, segments: segments, active: tab == .highlights, play: player.seek)
        }
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
  }

  private func page(_ target: MediaTab, @ViewBuilder content: () -> some View) -> some View {
    content()
      .opacity(tab == target ? 1 : 0)
      .allowsHitTesting(tab == target)
      .accessibilityHidden(tab != target)
  }
}

/// Isolates `player.time` observation inside the transcript tab so `MediaScreen.body` never invalidates on playback ticks.
struct MediaTranscriptTab: View {
  let readable: ReadableTranscript?
  let chapters: [Outline.Chapter]
  let keyPoints: [Range<Duration>]
  let notes: [Note]
  let mode: SubtitleMode
  let order: SubtitleStyle.BilingualOrder
  let player: Player
  let recognizing: Fraction?
  let job: Job?
  @Binding var follow: TranscriptFollow
  @Binding var chosen: ClosedRange<Int>?
  @Binding var searching: Bool
  let actions: (ReadableTranscript) -> PassageActions
  let play: (Duration) -> Void
  let fix: (JobLine.Fix) -> Void
  let pauseJob: () -> Void
  @State private var playingSentence: Int?

  var body: some View {
    if let readable {
      TranscriptView(
        transcript: readable, chapters: chapters, keyPoints: keyPoints, notes: notes, mode: mode, order: order,
        playing: playingSentence, growing: recognizing != nil, follow: $follow, chosen: $chosen, searching: $searching,
        actions: actions(readable), play: { play(readable.segments[$0].start) }
      )
      .background { PlayingSentenceTracker(segments: readable.segments, player: player, playing: $playingSentence) }
      .overlay(alignment: .bottom) {
        if let recognizing { RecognitionCard(progress: recognizing, pause: pauseJob).padding(Spacing.s) }
      }
    } else {
      TranscriptPending(job: job, act: fix)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
  }
}

/// Keeps `player.time` observation inside the key-points tab so playback ticks never invalidate `MediaScreen`.
struct MediaKeyPointsTab: View {
  let item: Item
  let player: Player
  let page: KeyPointsPage?
  let frames: KeyPointFrames
  let active: Bool
  let open: (KeyPoint) -> Void

  var body: some View {
    KeyPointsPanel(
      item: item.id, media: item, page: page, current: active ? currentKeyPoint : nil, frames: frames, open: open)
  }

  private var currentKeyPoint: (index: Int, progress: Double?)? {
    let playback = KeyPointPlayback(page?.keyPoints?.points ?? [])
    guard let index = playback.playing(at: player.time) else { return nil }
    let span = playback.spans[index]
    let length = Double((span.upperBound - span.lowerBound).roundedMilliseconds)
    return (index, Double((player.time - span.lowerBound).roundedMilliseconds) / max(length, 1))
  }
}
