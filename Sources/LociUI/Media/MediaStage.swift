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

/// A video's page: the picture as large as the page allows, its controls over its foot, and under it the title with
/// where it comes from, the whole held in the middle of the page. While it plays the controls rest out of sight, back
/// as soon as the pointer moves over the picture. Only `player.time` leaves follow the clock.
struct VideoStage: View {
  let model: StageModel
  /// Room the page leaves at the right of its top bar for the button that brings the panel back.
  var trailingRoom: CGFloat = 0
  @State private var awake = true
  @State private var overControls = false
  @State private var pointerInside = false
  @State private var restTask: Task<Void, Never>?
  @State private var shortcutsOpen = false

  var body: some View {
    Group {
      if model.fullScreen {
        immersiveStage
      } else {
        windowedStage
      }
    }
    .onChange(of: model.player.playing) { _, playing in
      if !playing {
        wake()
      } else if pointerInside {
        restSoon()
      }
    }
    .onDisappear { restTask?.cancel() }
  }

  private var controlsShown: Bool {
    awake || !model.player.playing || model.menuOpen || shortcutsOpen
  }

  private var windowedStage: some View {
    GeometryReader { frame in
      let tight = frame.size.height < 560
      let side: CGFloat = tight ? Spacing.l : Spacing.xl
      let titleRoom: CGFloat = tight ? 58 : 104
      let room = max(frame.size.height - Size.pageBar - Spacing.l - titleRoom, 120)
      let width = max(min(frame.size.width - side * 2, room * 16 / 9), 0)
      VStack(alignment: .leading, spacing: 0) {
        screen(compact: width < Self.compactWidth, corner: Radius.cover)
          .frame(width: width, height: width * 9 / 16)
        VStack(alignment: .leading, spacing: tight ? 3 : 6) {
          Text(serif: model.item.title, Typography.mediaTitle)
            .foregroundStyle(Palette.ink)
            .lineLimit(tight ? 1 : 2)
            .fixedSize(horizontal: false, vertical: true)
          ItemMeta(item: model.item)
          if !tight { WhyLine(item: model.item).padding(.top, Spacing.xxs) }
        }
        .padding(.horizontal, 2)
        .padding(.top, tight ? Spacing.s : 18)
      }
      .frame(width: width)
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .padding(.top, Size.pageBar)
      .padding(.bottom, Spacing.l)
    }
    .overlay(alignment: .topTrailing) {
      if let only = model.onlyKeyPoints {
        OnlyKeyPointsButton(on: only).topCorner().padding(.trailing, trailingRoom)
      }
    }
  }

  private var immersiveStage: some View {
    ZStack(alignment: .bottom) {
      Color.black.ignoresSafeArea()
      picture(corner: 0)
        .aspectRatio(16 / 9, contentMode: .fit)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
      if controlsShown {
        transport(compact: false, corner: 0)
          .padding(.horizontal, Spacing.m)
          .transition(.opacity)
      }
    }
    .onContinuousHover { phase in pointer(phase) }
    .onTapGesture { wake() }
  }

  private func screen(compact: Bool, corner: CGFloat) -> some View {
    picture(corner: corner)
      .overlay {
        RoundedRectangle(cornerRadius: corner, style: .continuous)
          .strokeBorder(Palette.lineStrong, lineWidth: Size.hairline)
      }
      .overlay(alignment: .bottom) {
        if controlsShown { transport(compact: compact, corner: corner).transition(.opacity) }
      }
      .onContinuousHover { phase in pointer(phase) }
  }

  private func transport(compact: Bool, corner: CGFloat) -> some View {
    VideoTransport(model: model, compact: compact, shortcutsOpen: $shortcutsOpen, corner: corner)
      .onHover { overControls = $0 }
  }

  private func picture(corner: CGFloat) -> some View {
    Cover(item: model.item, corner: corner)
      .overlay {
        if !model.player.soundOnly { VideoSurface(player: model.player.engine) }
      }
      .overlay(alignment: .bottom) {
        if model.subtitlesShown, let transcript = model.transcript {
          VideoSubtitleLeaf(
            transcript: transcript, player: model.player, mode: model.subtitles, style: model.style
          ) { model.style.lift = $0 }
          .padding(.bottom, controlsShown ? VideoTransport.lift : 0)
          .animation(Motion.standard, value: controlsShown)
        }
      }
      .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
  }

  private func pointer(_ phase: HoverPhase) {
    switch phase {
    case .active:
      pointerInside = true
      wake()
      restSoon()
    case .ended:
      pointerInside = false
      restTask?.cancel()
      if model.player.playing { rest() }
    }
  }

  private func wake() {
    guard !awake else { return }
    withAnimation(Motion.quick) { awake = true }
  }

  private func rest() {
    guard awake, !overControls else { return }
    withAnimation(.easeOut(duration: 0.4)) { awake = false }
    if model.fullScreen { NSCursor.setHiddenUntilMouseMoves(true) }
  }

  /// Lets the controls rest once the pointer has kept still a while over a playing picture; they stay while it has not
  /// come over the picture since they showed.
  private func restSoon() {
    restTask?.cancel()
    restTask = Task {
      try? await Task.sleep(for: .seconds(2.5))
      guard !Task.isCancelled, model.player.playing else { return }
      rest()
    }
  }

  /// Below this the picture is too narrow for every control; the chapter and the speed fold away.
  static let compactWidth: CGFloat = 520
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
