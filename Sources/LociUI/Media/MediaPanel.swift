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
  let ask: (Note) -> Void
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
            content: .item(item.id), placed: note, selected: selected == note.id, flash: nil, ask: { ask(note.note) }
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
      if case .none = JobLine(job) {
        Image(systemName: Symbols.recognizing).font(.system(size: 22, weight: .light)).foregroundStyle(Palette.inkFaint)
      } else {
        JobDetail(line: JobLine(job), act: act)
      }
    }
    .padding(Spacing.l)
  }
}

/// Over the foot of the transcript while speech is recognized: how far along.
struct RecognitionCard: View {
  let progress: Fraction

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.xs) {
      HStack(spacing: 7) {
        Image(systemName: Symbols.recognizing).font(.system(size: 12, weight: .medium)).foregroundStyle(Palette.accent)
        Text(
          joining: Text(.loci("job.recognizing")), Text(verbatim: " \(Int((progress.value * 100).rounded()))%"))
      }
      .font(.system(size: 12, weight: .medium).monospaced())
      .foregroundStyle(Palette.inkMuted)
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
  case transcript, keyPoints, conversation, highlights

  /// An episode's transcript is its page, so its panel has no transcript.
  static func all(for item: Item) -> [(value: MediaTab, title: LocalizedStringResource)] {
    let rest: [(value: MediaTab, title: LocalizedStringResource)] = [
      (.keyPoints, .loci("panel.keyPoints")), (.conversation, .loci("panel.conversation")),
      (.highlights, .loci("panel.highlights")),
    ]
    if case .audio = item.kind { return rest }
    return [(.transcript, .loci("panel.transcript"))] + rest
  }
}

/// Keeps visited media side-panel tabs mounted so switching between transcript, key points, conversation,
/// and highlights never tears down subscriptions or scroll state.
struct MediaTabContent<TranscriptContent: View>: View {
  let item: Item
  let tab: MediaTab
  let visited: Set<MediaTab>
  let player: Player
  let keyPoints: KeyPointsPage?
  let frames: KeyPointFrames
  @Binding var draft: PassageDraft?
  let notes: [Note]
  let segments: [Transcript.Segment]
  let play: (Duration) -> Void
  let reveal: @MainActor (Locator) -> Void
  let ask: (Locator, String) -> Void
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
      if shown.contains(.conversation) {
        page(.conversation) {
          ConversationScreen(
            ref: .item(item.id), draft: $draft, revealPassage: reveal, scene: ReadingScene(item.kind))
        }
      }
      if shown.contains(.highlights) {
        page(.highlights) {
          MediaNotesPage(
            item: item, notes: notes, segments: segments, active: tab == .highlights, play: player.seek,
            ask: { ask($0.locator, $0.excerpt ?? "") })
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
