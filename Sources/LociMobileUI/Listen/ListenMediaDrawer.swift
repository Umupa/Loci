import LociModel
import LociReaderKit
import SwiftUI

/// Chapters and bilingual transcript drawer for `ListenPage`: subscribes to `ItemMedia(item:)` via its caller,
/// highlights the live chapter or spoken sentence as playback advances, and seeks immediately on tap.
struct ListenMediaDrawer: View {
  let media: MediaPage?
  let player: Player?
  @State private var tab: Int

  init(media: MediaPage?, player: Player?) {
    self.media = media
    self.player = player
    let hasChapters = media?.outline?.chapters.isEmpty == false
    let hasTranscript = media?.transcript?.segments.isEmpty == false
    _tab = State(initialValue: !hasChapters && hasTranscript ? 1 : 0)
  }

  var body: some View {
    VStack(spacing: 12) {
      Segments(
        names: [
          String(localized: .mobile("listen.chapters")),
          String(localized: .mobile("listen.transcript")),
        ],
        chosen: $tab
      )
      .padding(.horizontal, 20)
      .padding(.top, 16)
      if tab == 0 {
        ChaptersList(chapters: media?.outline?.chapters ?? [], player: player)
      } else {
        TranscriptList(media: media, player: player)
      }
    }
    .background(Backdrop())
  }
}

/// Pure lookups for which chapter or sentence is playing at a given time.
enum ListenMediaFollow {
  static func chapterIndex(in chapters: [Outline.Chapter], at time: Duration) -> Int? {
    guard !chapters.isEmpty else { return nil }
    var low = 0
    var high = chapters.count
    while low < high {
      let mid = (low + high) / 2
      if chapters[mid].start <= time {
        low = mid + 1
      } else {
        high = mid
      }
    }
    return low > 0 ? low - 1 : nil
  }

  static func segmentIndex(in segments: [Transcript.Segment], at time: Duration) -> Int? {
    guard !segments.isEmpty else { return nil }
    var low = 0
    var high = segments.count
    while low < high {
      let mid = (low + high) / 2
      if segments[mid].start <= time {
        low = mid + 1
      } else {
        high = mid
      }
    }
    return low > 0 ? low - 1 : nil
  }

  static func translation(for media: MediaPage?) -> LociModel.Translation? {
    guard let transcript = media?.transcript else { return nil }
    if let ready = media?.translations.first(where: { $0.fits(transcript) }) { return ready }
    if let growing = media?.translating, !growing.lines.isEmpty { return growing }
    return nil
  }
}

/// Isolates `player.time` observation in a zero-size leaf so chapter and transcript lists only update when the
/// active index crosses a boundary.
private struct MobilePlayingChapterTracker: View {
  let chapters: [Outline.Chapter]
  let player: Player?
  @Binding var current: Int?

  var body: some View {
    let resolved = ListenMediaFollow.chapterIndex(in: chapters, at: player?.time ?? .zero)
    Color.clear
      .frame(width: 0, height: 0)
      .allowsHitTesting(false)
      .onChange(of: resolved, initial: true) { _, next in
        if current != next { current = next }
      }
  }
}

private struct MobilePlayingSegmentTracker: View {
  let segments: [Transcript.Segment]
  let player: Player?
  @Binding var current: Int?

  var body: some View {
    let resolved = ListenMediaFollow.segmentIndex(in: segments, at: player?.time ?? .zero)
    Color.clear
      .frame(width: 0, height: 0)
      .allowsHitTesting(false)
      .onChange(of: resolved, initial: true) { _, next in
        if current != next { current = next }
      }
  }
}

private struct ChaptersList: View {
  let chapters: [Outline.Chapter]
  let player: Player?
  @State private var current: Int?

  var body: some View {
    if chapters.isEmpty {
      ContentUnavailableView {
        Text(.mobile("listen.noChapters"))
          .font(Typeface.body)
          .foregroundStyle(Ink.inkMuted)
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity)
    } else {
      ScrollViewReader { proxy in
        ScrollView {
          LazyVStack(spacing: 4) {
            ForEach(Array(chapters.enumerated()), id: \.offset) { index, chapter in
              MobileChapterRow(index: index, chapter: chapter, active: index == current) {
                player?.seek(to: chapter.start)
                if player?.playing != true { player?.play() }
              }
              .equatable()
              .id(index)
            }
          }
          .padding(.horizontal, 12)
          .padding(.bottom, 24)
        }
        .background { MobilePlayingChapterTracker(chapters: chapters, player: player, current: $current) }
        .onAppear {
          let initial = current ?? ListenMediaFollow.chapterIndex(in: chapters, at: player?.time ?? .zero)
          if let initial { proxy.scrollTo(initial, anchor: .center) }
        }
      }
    }
  }
}

private struct MobileChapterRow: View, Equatable {
  let index: Int
  let chapter: Outline.Chapter
  let active: Bool
  let tap: () -> Void

  nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
    lhs.index == rhs.index && lhs.chapter == rhs.chapter && lhs.active == rhs.active
  }

  var body: some View {
    Button(action: tap) {
      HStack(alignment: .firstTextBaseline, spacing: 12) {
        Text(verbatim: ListenClock.text(chapter.start))
          .font(Typeface.monoSmall)
          .foregroundStyle(active ? Ink.accentInk : Ink.inkMuted)
          .frame(width: 50, alignment: .leading)
        Text(verbatim: chapter.title)
          .font(active ? Typeface.line.weight(.semibold) : Typeface.line)
          .foregroundStyle(active ? Ink.accentInk : Ink.ink)
          .multilineTextAlignment(.leading)
          .frame(maxWidth: .infinity, alignment: .leading)
      }
      .padding(.horizontal, 14)
      .padding(.vertical, 11)
      .background(
        Ink.accent.opacity(active ? 0.14 : 0),
        in: .rect(cornerRadius: 12, style: .continuous)
      )
      .contentShape(.rect)
    }
    .buttonStyle(.plain)
  }
}

private struct TranscriptList: View {
  let media: MediaPage?
  let player: Player?
  @State private var current: Int?

  var body: some View {
    let segments = media?.transcript?.segments ?? []
    if segments.isEmpty {
      ContentUnavailableView {
        Text(.mobile("listen.noTranscript"))
          .font(Typeface.body)
          .foregroundStyle(Ink.inkMuted)
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity)
    } else {
      let translation = ListenMediaFollow.translation(for: media)
      ScrollViewReader { proxy in
        ScrollView {
          LazyVStack(alignment: .leading, spacing: 6) {
            ForEach(Array(segments.enumerated()), id: \.offset) { index, segment in
              let active = index == current
              let translated = translation.flatMap { index < $0.lines.count ? $0.lines[index] : nil }
              TranscriptSentenceRow(
                index: index, segment: segment, translated: translated, active: active,
                speaker: segment.speaker.flatMap { media?.transcript?.name(ofSpeaker: $0) }
              ) {
                player?.seek(to: segment.start)
                if player?.playing != true { player?.play() }
              }
              .equatable()
              .id(index)
            }
          }
          .padding(.horizontal, 12)
          .padding(.bottom, 28)
        }
        .background { MobilePlayingSegmentTracker(segments: segments, player: player, current: $current) }
        .onAppear {
          let initial = current ?? ListenMediaFollow.segmentIndex(in: segments, at: player?.time ?? .zero)
          if let initial { proxy.scrollTo(initial, anchor: .center) }
        }
        .onChange(of: current) { _, next in
          if let next {
            withAnimation(.easeOut(duration: 0.25)) {
              proxy.scrollTo(next, anchor: .center)
            }
          }
        }
      }
    }
  }
}

private struct TranscriptSentenceRow: View, Equatable {
  let index: Int
  let segment: Transcript.Segment
  let translated: String?
  let active: Bool
  let speaker: String?
  let tap: () -> Void

  nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
    lhs.index == rhs.index && lhs.segment == rhs.segment && lhs.translated == rhs.translated
      && lhs.active == rhs.active && lhs.speaker == rhs.speaker
  }

  var body: some View {
    Button(action: tap) {
      HStack(alignment: .top, spacing: 10) {
        RoundedRectangle(cornerRadius: 1.5)
          .fill(Ink.accent.opacity(active ? 1 : 0))
          .frame(width: 3)
        VStack(alignment: .leading, spacing: 4) {
          HStack(spacing: 8) {
            Text(verbatim: ListenClock.text(segment.start))
              .font(Typeface.monoSmall)
              .foregroundStyle(active ? Ink.accentInk : Ink.inkMuted)
            if let speaker {
              Text(verbatim: speaker)
                .font(Typeface.small.weight(.medium))
                .foregroundStyle(Ink.inkMuted)
                .lineLimit(1)
            }
          }
          Text(verbatim: segment.text)
            .font(active ? Typeface.body.weight(.medium) : Typeface.body)
            .foregroundStyle(Ink.ink)
            .multilineTextAlignment(.leading)
          if let translated, !translated.isEmpty {
            Text(verbatim: translated)
              .font(Typeface.small)
              .foregroundStyle(Ink.inkMuted)
              .multilineTextAlignment(.leading)
          }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
      }
      .padding(.horizontal, 10)
      .padding(.vertical, 9)
      .background(
        Ink.accent.opacity(active ? 0.12 : 0),
        in: .rect(cornerRadius: 12, style: .continuous)
      )
      .contentShape(.rect)
    }
    .buttonStyle(.plain)
  }
}
