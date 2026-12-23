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
  let pauseJob: () -> Void
  let resumeJob: () -> Void
  let cancelJob: () -> Void
}

/// Isolates `player.time` observation for the chapter list so playback ticks never rebuild `EpisodePage`.
struct EpisodeChaptersLeaf: View {
  let chapters: [Outline.Chapter]
  let player: Player
  let choose: (Outline.Chapter) -> Void

  var body: some View {
    EpisodeChapters(
      chapters: chapters, current: chapters.last { $0.start <= player.time }, moving: player.playing,
      play: { start in
        if let chapter = chapters.first(where: { $0.start == start }) { choose(chapter) }
      })
  }
}

/// The top of an episode's page: a small cover beside the show, the title, the date and length, and the
/// play button, with the translate control beside it for a transcript in another language.
struct EpisodeHead: View {
  let item: Item
  let length: Duration
  let playing: Bool
  let canPlay: Bool
  let language: EpisodeState.Language
  let mode: Binding<SubtitleMode>
  let toggle: () -> Void
  let translate: () -> Void
  var pauseTranslation: () -> Void = {}
  var resumeTranslation: () -> Void = {}
  var cancelTranslation: () -> Void = {}

  var body: some View {
    HStack(alignment: .top, spacing: Spacing.l) {
      SquareCover(item: item, corner: Radius.cover)
        .frame(width: Size.episodeCover, height: Size.episodeCover)
        .overlay(
          RoundedRectangle(cornerRadius: Radius.cover, style: .continuous)
            .strokeBorder(Palette.lineStrong, lineWidth: Size.hairline)
        )
        .shadow(color: .black.opacity(0.14), radius: 12, y: 8)
      VStack(alignment: .leading, spacing: 0) {
        if let show = item.site ?? item.authors.first {
          SourceName(item: item, name: show).font(Typography.bodyEmphasis).foregroundStyle(Palette.inkMuted)
        }
        Text(serif: item.title, Typography.mediaTitle)
          .foregroundStyle(Palette.ink)
          .fixedSize(horizontal: false, vertical: true)
          .padding(.top, 4)
        Text(verbatim: facts).font(Typography.mono).foregroundStyle(Palette.inkMuted).padding(.top, 6)
        HStack(spacing: Spacing.xs) {
          PlayButton(playing: playing, action: toggle).disabled(!canPlay)
          if language != .none {
            EpisodeLanguageControl(
              language: language, mode: mode, translate: translate, pauseTranslation: pauseTranslation,
              resumeTranslation: resumeTranslation, cancelTranslation: cancelTranslation
            )
            .transition(.opacity.combined(with: .scale(scale: 0.85, anchor: .leading)))
          }
        }
        .padding(.top, Spacing.s)
        .animation(Motion.standard, value: language == .none)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
  }

  /// The day it came out and how long it runs.
  private var facts: String {
    var parts: [String] = []
    if let published = item.published { parts.append(published.date.formatted(date: .abbreviated, time: .omitted)) }
    if length > .zero {
      parts.append(length.formatted(.units(allowed: [.hours, .minutes], width: .abbreviated)))
    }
    return parts.joined(separator: "  ·  ")
  }
}

/// Plays or pauses the episode: a solid amber capsule with dark ink, matching the floating play card.
private struct PlayButton: View {
  let playing: Bool
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      HStack(spacing: 6) {
        Image(systemName: playing ? Symbols.pause : Symbols.play)
          .font(.system(size: 12, weight: .bold))
          .contentTransition(.symbolEffect(.replace))
        Text(playing ? .loci("player.pause") : .loci("player.play"))
      }
      .font(Typography.buttonStrong)
      .foregroundStyle(Palette.onAccent)
      .padding(.horizontal, Spacing.m)
      .frame(height: Size.episodePlay)
      .background(Capsule().fill(Palette.accent))
      .contentShape(Capsule())
    }
    .buttonStyle(PressStyle())
  }
}

/// The episode's chapters, the one playing in ink with an amber mark; a click plays from one.
struct EpisodeChapters: View {
  let chapters: [Outline.Chapter]
  let current: Outline.Chapter?
  /// The sound is playing, so the chapter's mark moves.
  let moving: Bool
  let play: (Duration) -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      ForEach(chapters, id: \.start) { chapter in
        ChapterRow(chapter: chapter, current: chapter == current, moving: moving) { play(chapter.start) }
      }
    }
  }
}

private struct ChapterRow: View {
  let chapter: Outline.Chapter
  let current: Bool
  let moving: Bool
  let action: () -> Void
  @Environment(\.reducesMotion) private var reduceMotion
  @State private var hovering = false

  var body: some View {
    Button(action: action) {
      HStack(alignment: .firstTextBaseline, spacing: Spacing.s) {
        Text(verbatim: MediaTime.text(chapter.start))
          .font(Typography.mono)
          .foregroundStyle(current ? Palette.accentInk : Palette.inkMuted)
          .frame(width: Size.timeColumn + Spacing.s, alignment: .leading)
        Text(verbatim: chapter.title)
          .font(current ? Typography.bodyEmphasis : Typography.body)
          .foregroundStyle(current ? Palette.ink : Palette.inkMuted)
        Spacer(minLength: 0)
        if current {
          Image(systemName: Symbols.chapterPlaying).font(.system(size: 11, weight: .semibold))
            .foregroundStyle(Palette.accent)
            .symbolEffect(.variableColor.iterative, options: .repeating, isActive: moving && !reduceMotion)
        }
      }
      .padding(.horizontal, Spacing.xs)
      .frame(minHeight: 30)
      .background(RoundedRectangle(cornerRadius: Radius.row).fill(hovering ? Palette.fill : .clear))
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .onHover { hovering = $0 }
  }
}

/// The scrubber, skips, chapter title, key-point toggle and speed directly under an episode's head.
/// Time observation is isolated in leaf subviews so the static buttons never rebuild at 4Hz.
struct EpisodeControls: View {
  let player: Player
  let timeline: Timeline
  let onlyKeyPoints: Binding<Bool>?
  @State private var width: CGFloat = Size.episodeColumn

  private var compact: Bool { width < 460 }

  var body: some View {
    VStack(spacing: 2) {
      EpisodeScrubberLeaf(player: player, timeline: timeline, onlyKeyPoints: onlyKeyPoints?.wrappedValue == true)
      HStack(spacing: Spacing.xxs) {
        EpisodeElapsedLeaf(player: player)
        RoundIconButton(symbol: Symbols.back15, title: .loci("player.skipBack"), size: 28, symbolSize: 14) {
          player.skip(by: .seconds(-15))
        }
        .padding(.leading, Spacing.xxs)
        RoundIconButton(symbol: Symbols.forward30, title: .loci("player.skipForward"), size: 28, symbolSize: 14) {
          player.skip(by: .seconds(30))
        }
        if !compact {
          EpisodeChapterLeaf(player: player, timeline: timeline)
        }
        Spacer(minLength: Spacing.xs)
        if let onlyKeyPoints { OnlyKeyPointsButton(on: onlyKeyPoints) }
        SpeedChip(player: player)
        EpisodeRemainingLeaf(player: player, length: timeline.length)
      }
    }
    .onGeometryChange(for: CGFloat.self, of: \.size.width) { width = $0 }
  }
}

private struct EpisodeScrubberLeaf: View {
  let player: Player
  let timeline: Timeline
  let onlyKeyPoints: Bool

  var body: some View {
    Scrubber(timeline: timeline, time: player.time, onlyKeyPoints: onlyKeyPoints, seek: player.seek)
  }
}

private struct EpisodeElapsedLeaf: View {
  let player: Player

  var body: some View {
    Text(verbatim: MediaTime.text(player.time))
      .font(Typography.clock)
      .foregroundStyle(Palette.inkMuted)
      .fixedSize()
  }
}

private struct EpisodeChapterLeaf: View {
  let player: Player
  let timeline: Timeline

  var body: some View {
    if let chapter = timeline.chapter(at: player.time) {
      Text(verbatim: "·")
        .font(.system(size: 12))
        .foregroundStyle(Palette.inkFaint)
        .padding(.leading, 2)
      Text(verbatim: chapter.title)
        .font(.system(size: 12))
        .foregroundStyle(Palette.inkMuted)
        .lineLimit(1)
    }
  }
}

private struct EpisodeRemainingLeaf: View {
  let player: Player
  let length: Duration

  var body: some View {
    Text(verbatim: MediaTime.remaining(at: player.time, of: length))
      .font(Typography.clock)
      .foregroundStyle(Palette.inkMuted)
      .padding(.leading, Spacing.xxs)
      .fixedSize()
  }
}
