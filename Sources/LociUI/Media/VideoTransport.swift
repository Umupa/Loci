import LociModel
import LociReaderKit
import SwiftUI

/// The controls laid over the foot of a video, on a shade that darkens toward the edge: the progress bar across, and
/// under it play, the time and the chapter at one end, speed, subtitles and full screen at the other. They are lettered
/// light whatever the window's appearance, as they always stand on the picture.
struct VideoTransport: View {
  let model: StageModel
  /// Drops the chapter and the speed, for a picture too narrow for every control.
  let compact: Bool
  @Binding var shortcutsOpen: Bool
  /// The rounding of the picture's lower corners, which the shade follows.
  var corner: CGFloat = Radius.cover

  var body: some View {
    VStack(spacing: 0) {
      VideoScrubberLeaf(
        player: model.player, timeline: model.timeline, onlyKeyPoints: model.onlyKeyPoints?.wrappedValue == true)
      HStack(spacing: Spacing.xxs) {
        RoundIconButton(
          symbol: model.player.playing ? Symbols.pause : Symbols.play,
          title: model.player.playing ? .loci("player.pause") : .loci("player.play"), symbolSize: 17
        ) { model.toggle() }
        .disabled(!model.player.canPlay)
        VideoClockLeaf(player: model.player, length: model.timeline.length)
        if !compact {
          VideoChapterLeaf(player: model.player, timeline: model.timeline)
        }
        Spacer(minLength: Spacing.xs)
        if !compact { SpeedChip(player: model.player) }
        SubtitleMenuButton(model: model, shortcutsOpen: $shortcutsOpen)
        RoundIconButton(
          symbol: model.fullScreen ? Symbols.collapse : Symbols.fullScreen,
          title: .loci("player.fullScreen"), symbolSize: 14, action: model.toggleFullScreen)
      }
      .padding(.leading, -6)
      .padding(.trailing, -4)
    }
    .padding(.horizontal, Self.inset)
    .padding(.top, Self.shade)
    .padding(.bottom, Spacing.xs)
    .background(
      LinearGradient(
        stops: [
          .init(color: .black.opacity(0), location: 0), .init(color: .black.opacity(0.32), location: 0.45),
          .init(color: .black.opacity(0.62), location: 1),
        ], startPoint: .top, endPoint: .bottom
      )
      .clipShape(UnevenRoundedRectangle(bottomLeadingRadius: corner, bottomTrailingRadius: corner, style: .continuous))
      .allowsHitTesting(false)
    )
    .environment(\.colorScheme, .dark)
  }

  /// How far the controls keep from the picture's sides.
  static let inset: CGFloat = 14
  /// How far the shade rises above the progress bar.
  static let shade: CGFloat = 40
  /// How far subtitles rise while the controls show, to stand clear of them.
  static let lift: CGFloat = 58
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
    HStack(spacing: 0) {
      Text(verbatim: MediaTime.text(player.time)).foregroundStyle(Palette.ink)
      Text(verbatim: " / \(MediaTime.text(length))").foregroundStyle(Palette.inkMuted)
    }
    .font(Typography.clock)
    .padding(.leading, 2)
    .fixedSize()
  }
}

private struct VideoChapterLeaf: View {
  let player: Player
  let timeline: Timeline

  var body: some View {
    if let chapter = timeline.chapter(at: player.time) {
      HStack(spacing: Spacing.xs) {
        Text(verbatim: "·").foregroundStyle(Palette.inkFaint)
        Text(verbatim: chapter.title).foregroundStyle(Palette.inkMuted).lineLimit(1).truncationMode(.tail)
      }
      .font(.system(size: 12))
      .padding(.leading, Spacing.xxs)
      .help(Text(verbatim: chapter.title))
    }
  }
}
