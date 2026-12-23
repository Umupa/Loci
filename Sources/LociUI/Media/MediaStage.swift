import AVKit
import LociModel
import LociReaderKit
import SwiftUI

/// What the stage of a video or audio item needs from the page around it.
struct StageModel {
  let item: Item
  let player: Player
  let timeline: Timeline
  let transcript: ReadableTranscript?
  @Binding var subtitles: SubtitleMode
  @Binding var subtitlesShown: Bool
  @Binding var menuOpen: Bool
  @Binding var style: SubtitleStyle
  /// `nil` until there are key points to play alone.
  let onlyKeyPoints: Binding<Bool>?
  /// How subtitles look is open beside the stage.
  let styling: Bool
  var fullScreen = false
  let openStyle: () -> Void
  /// Plays or pauses, through the window, where what plays is kept.
  let toggle: () -> Void
  var toggleFullScreen: () -> Void = {}
}

/// A video's page: the picture, the progress bar, the controls, and the title with where it comes from.
/// Constrains the 16:9 frame bidirectionally so controls and title stay visible even at the minimum window size,
/// and isolates 4Hz `player.time` observation inside small leaf views.
struct VideoStage: View {
  let model: StageModel
  @State private var fullControlsVisible = true
  @State private var hideTask: Task<Void, Never>?
  @State private var shortcutsOpen = false

  var body: some View {
    if model.fullScreen {
      immersiveStage
    } else {
      windowedStage
    }
  }

  private var windowedStage: some View {
    GeometryReader { frame in
      let tight = frame.size.height < 520
      let topInset: CGFloat = 44
      let bottomInset: CGFloat = tight ? 16 : 32
      let chromeReserve: CGFloat = tight ? 136 : 168
      let maxWidth = max(frame.size.width - 52, 0)
      let maxHeight = max(frame.size.height - topInset - bottomInset - chromeReserve, 120)
      let width = min(maxWidth, maxHeight * 16 / 9)
      let height = width * 9 / 16
      VStack(alignment: .leading, spacing: 0) {
        picture.frame(width: width, height: height)
        VideoScrubberLeaf(
          player: model.player, timeline: model.timeline,
          onlyKeyPoints: model.onlyKeyPoints?.wrappedValue == true
        )
        .padding(.horizontal, 2)
        .padding(.top, tight ? Spacing.s : Spacing.m)
        controls(compact: width < Self.compactWidth).padding(.top, 6)
        Text(serif: model.item.title, Typography.mediaTitle)
          .foregroundStyle(Palette.ink)
          .lineLimit(tight ? 1 : 2)
          .fixedSize(horizontal: false, vertical: true)
          .padding(.horizontal, 2)
          .padding(.top, tight ? 10 : 18)
          .padding(.bottom, tight ? 4 : 7)
        ItemMeta(item: model.item).padding(.horizontal, 2)
        if !tight {
          WhyLine(item: model.item).padding(.horizontal, 2).padding(.top, 10)
        }
      }
      .frame(width: width)
      .padding(.top, topInset)
      .padding(.bottom, bottomInset)
      .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
  }

  private var immersiveStage: some View {
    ZStack(alignment: .bottom) {
      Color.black.ignoresSafeArea()
      picture
        .aspectRatio(16 / 9, contentMode: .fit)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
      if fullControlsVisible {
        VStack(spacing: Spacing.xxs) {
          VideoScrubberLeaf(
            player: model.player, timeline: model.timeline,
            onlyKeyPoints: model.onlyKeyPoints?.wrappedValue == true)
          controls(compact: false)
        }
        .padding(.horizontal, Spacing.m)
        .padding(.vertical, Spacing.s)
        .frame(maxWidth: 780)
        .solidGlass(in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        .shadow(color: .black.opacity(0.35), radius: 24, y: 12)
        .padding(.horizontal, Spacing.l)
        .padding(.bottom, Spacing.l)
        .transition(.opacity.combined(with: .offset(y: 12)))
      }
    }
    .onContinuousHover { phase in
      switch phase {
      case .active: wakeFullControls()
      case .ended: break
      }
    }
    .onTapGesture { wakeFullControls() }
    .onAppear { wakeFullControls() }
    .onDisappear { hideTask?.cancel() }
  }

  private func wakeFullControls() {
    if !fullControlsVisible {
      withAnimation(Motion.quick) { fullControlsVisible = true }
    }
    hideTask?.cancel()
    hideTask = Task {
      try? await Task.sleep(for: .seconds(2))
      guard !Task.isCancelled, !model.menuOpen, !shortcutsOpen else { return }
      withAnimation(Motion.quick) { fullControlsVisible = false }
    }
  }

  private var picture: some View {
    Cover(item: model.item, corner: model.fullScreen ? 0 : Radius.cover)
      .overlay {
        if !model.player.soundOnly { VideoSurface(player: model.player.engine) }
      }
      .overlay(alignment: .bottom) {
        if model.subtitlesShown, let transcript = model.transcript {
          VideoSubtitleLeaf(
            transcript: transcript, player: model.player, mode: model.subtitles, style: model.style
          ) { model.style.lift = $0 }
        }
      }
      .clipShape(RoundedRectangle(cornerRadius: model.fullScreen ? 0 : Radius.cover, style: .continuous))
      .overlay {
        if !model.fullScreen {
          RoundedRectangle(cornerRadius: Radius.cover, style: .continuous)
            .strokeBorder(Palette.lineStrong, lineWidth: Size.hairline)
        }
      }
      .shadow(color: Color(nsColor: NSColor(rgb: 0x281905)).opacity(model.fullScreen ? 0 : 0.18), radius: 25, y: 18)
      .shadow(color: .black.opacity(model.fullScreen ? 0 : 0.1), radius: 3, y: 2)
  }

  /// Below this the picture is too narrow for every control; skipping, the chapter and the speed fold away
  /// and the subtitle chip keeps only its symbol.
  static let compactWidth: CGFloat = 520

  private func controls(compact: Bool) -> some View {
    HStack(spacing: Spacing.xxs) {
      RoundIconButton(
        symbol: model.player.playing ? Symbols.pause : Symbols.play,
        title: model.player.playing ? .loci("player.pause") : .loci("player.play"), symbolSize: 18
      ) { model.toggle() }
      .disabled(!model.player.canPlay)
      if !compact {
        RoundIconButton(symbol: Symbols.back5, title: .loci("player.back")) { model.player.skip(by: .seconds(-5)) }
        RoundIconButton(symbol: Symbols.forward5, title: .loci("player.forward")) {
          model.player.skip(by: .seconds(5))
        }
      }
      VideoClockLeaf(player: model.player, length: model.timeline.length)
      if !compact {
        VideoChapterLeaf(player: model.player, timeline: model.timeline)
      }
      Spacer(minLength: Spacing.xs)
      if let only = model.onlyKeyPoints { OnlyKeyPointsButton(on: only) }
      if !compact { SpeedChip(player: model.player) }
      SubtitleChip(model: model, symbol: true, named: !compact)
      RoundIconButton(
        symbol: Symbols.subtitleStyle, title: .loci("caption.title"), symbolSize: 14, on: model.styling,
        action: model.openStyle)
      if !compact {
        RoundIconButton(
          symbol: "keyboard", title: .loci("player.shortcuts"), symbolSize: 13, on: shortcutsOpen
        ) { shortcutsOpen.toggle() }
        .popover(isPresented: $shortcutsOpen, arrowEdge: .top) { VideoShortcutHelp() }
      }
      RoundIconButton(
        symbol: model.fullScreen ? Symbols.collapse : Symbols.fullScreen,
        title: .loci("player.fullScreen"), symbolSize: 15, action: model.toggleFullScreen)
    }
  }
}

private struct VideoScrubberLeaf: View {
  let player: Player
  let timeline: Timeline
  let onlyKeyPoints: Bool

  var body: some View {
    Scrubber(timeline: timeline, time: player.time, onlyKeyPoints: onlyKeyPoints, seek: player.seek)
  }
}

private struct VideoClockLeaf: View {
  let player: Player
  let length: Duration

  var body: some View {
    Text(verbatim: MediaTime.progress(at: player.time, of: length))
      .font(Typography.clock)
      .foregroundStyle(Palette.inkMuted)
      .padding(.leading, Spacing.xs)
      .fixedSize()
  }
}

private struct VideoChapterLeaf: View {
  let player: Player
  let timeline: Timeline

  var body: some View {
    if let chapter = timeline.chapter(at: player.time) {
      Text(verbatim: chapter.title)
        .font(.system(size: 12))
        .foregroundStyle(Palette.inkMuted)
        .lineLimit(1)
        .padding(.leading, Spacing.xs)
    }
  }
}

private struct VideoSubtitleLeaf: View {
  let transcript: ReadableTranscript
  let player: Player
  let mode: SubtitleMode
  let style: SubtitleStyle
  let move: (Int) -> Void

  var body: some View {
    VideoSubtitleLines(lines: lines, style: style, move: move).equatable()
  }

  private var lines: [SubtitleLine] {
    guard let index = TranscriptFollow.playing(in: transcript.segments, at: player.time),
      transcript.segments[index].end >= player.time
    else { return [] }
    return transcript.lines(index, mode: mode, order: style.order)
  }
}

private struct VideoSubtitleLines: View, Equatable {
  let lines: [SubtitleLine]
  let style: SubtitleStyle
  let move: (Int) -> Void

  nonisolated static func == (left: VideoSubtitleLines, right: VideoSubtitleLines) -> Bool {
    left.lines == right.lines && left.style == right.style
  }

  var body: some View {
    if !lines.isEmpty { SubtitleOverlay(lines: lines, style: style, move: move) }
  }
}
