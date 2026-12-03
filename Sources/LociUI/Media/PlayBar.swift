import LociModel
import LociReaderKit
import SwiftUI

/// The episode playing, wherever the window goes: a row at the foot of the sidebar, or its cover and play button
/// in the window's lower corner while the sidebar is folded. Clicking it opens it out where it is, to the
/// progress bar with the key points, the skips and the speed; its cover brings the episode's page back, and
/// stopping it stops the sound.
struct PlayBar: View {
  /// Where the bar sits, which sets how it looks before it opens.
  enum Place { case sidebar, corner }

  @Environment(\.standIns) private var standIns
  let episode: Item
  let player: Player
  let place: Place
  let open: () -> Void
  let stop: () -> Void
  @State private var opened = false
  @State private var hovering = false
  @State private var keyPoints: Feed<KeyPointsPage>?

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      head
      if opened {
        controls
          .padding(.top, Spacing.s)
          .transition(.opacity.combined(with: .offset(y: 6)))
      }
    }
    .padding(padding)
    .frame(width: place == .corner && opened ? Size.playBarCard : nil, alignment: .leading)
    .overlay(alignment: .bottom) {
      if place == .sidebar && !opened {
        PlayedLine(share: timeline.share(player.time))
          .padding(.leading, Size.playBarCover + Spacing.xs + 10)
          .padding(.trailing, Spacing.xs)
          .padding(.bottom, 3)
          .transition(.opacity)
      }
    }
    .background { ground }
    .contentShape(shape)
    .onHover { hovering = $0 }
    .animation(Motion.standard, value: opened)
    .animation(Motion.quick, value: hovering)
    .subscribing(ItemKeyPoints(item: episode.id), into: $keyPoints)
    .onAppear { if standIns?.playBarOpened == true { opened = true } }
  }

  @ViewBuilder private var head: some View {
    if place == .corner && !opened {
      HStack(spacing: Spacing.xxs) {
        Button {
          opened = true
        } label: {
          RingedCover(episode: episode, share: timeline.share(player.time))
        }
        .buttonStyle(PressStyle())
        .help(Text(verbatim: episode.title))
        .accessibilityLabel(Text(.loci("player.showControls")))
        if hovering {
          Text(verbatim: episode.title)
            .font(Typography.caption.weight(.semibold))
            .foregroundStyle(Palette.ink)
            .lineLimit(1)
            .frame(maxWidth: Size.playBarHoverTitle, alignment: .leading)
            .transition(.opacity.combined(with: .move(edge: .leading)))
        }
        toggle(size: 30)
      }
    } else {
      HStack(alignment: opened ? .top : .center, spacing: 10) {
        Button(action: open) {
          SquareCover(item: episode, corner: opened ? Radius.cover : Radius.small)
            .frame(width: coverSide, height: coverSide)
            .overlay(
              RoundedRectangle(cornerRadius: opened ? Radius.cover : Radius.small, style: .continuous)
                .strokeBorder(Palette.lineStrong, lineWidth: Size.hairline)
            )
            .opacity(player.playing ? 1 : 0.7)
        }
        .buttonStyle(PressStyle())
        .help(Text(.loci("player.openEpisode")))
        .accessibilityLabel(Text(.loci("player.openEpisode")))
        Button {
          opened.toggle()
        } label: {
          titles.contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(opened ? .loci("player.hideControls") : .loci("player.showControls")))
        if opened {
          RoundIconButton(symbol: Symbols.cancel, title: .loci("player.close"), size: 24, symbolSize: 10, action: stop)
            .foregroundStyle(Palette.inkMuted)
        } else {
          toggle(size: 28)
        }
      }
    }
  }

  private var titles: some View {
    VStack(alignment: .leading, spacing: 1) {
      Text(verbatim: episode.title)
        .font(opened ? Typography.bodyEmphasis : Typography.caption.weight(.semibold))
        .foregroundStyle(Palette.ink)
        .lineLimit(opened ? 2 : 1)
        .fixedSize(horizontal: false, vertical: true)
      HStack(spacing: Spacing.xxs) {
        if let show = episode.site ?? episode.authors.first {
          Text(verbatim: show).lineLimit(1)
        }
        Spacer(minLength: 0)
        if !opened {
          Text(verbatim: MediaTime.remaining(at: player.time, of: timeline.length))
            .monospacedDigit()
            .foregroundStyle(Palette.inkFaint)
            .fixedSize()
        }
      }
      .font(.system(size: 11))
      .foregroundStyle(Palette.inkMuted)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  private var controls: some View {
    VStack(spacing: 0) {
      Scrubber(timeline: timeline, time: player.time, seek: player.seek)
      HStack {
        Text(verbatim: MediaTime.text(player.time))
        Spacer(minLength: 0)
        Text(verbatim: MediaTime.remaining(at: player.time, of: timeline.length))
      }
      .font(.system(size: 10.5).monospacedDigit())
      .foregroundStyle(Palette.inkFaint)
      HStack(spacing: 0) {
        SpeedChip(player: player).frame(width: Size.speedChip, alignment: .leading)
        Spacer(minLength: 0)
        RoundIconButton(symbol: Symbols.back15, title: .loci("player.skipBack"), size: 28, symbolSize: 15) {
          player.skip(by: .seconds(-15))
        }
        MainPlayButton(player: player).padding(.horizontal, 2)
        RoundIconButton(symbol: Symbols.forward30, title: .loci("player.skipForward"), size: 28, symbolSize: 15) {
          player.skip(by: .seconds(30))
        }
        Spacer(minLength: 0)
        Color.clear.frame(width: Size.speedChip, height: 1)
      }
      .padding(.top, Spacing.xxs)
    }
  }

  private func toggle(size: CGFloat) -> some View {
    RoundIconButton(
      symbol: player.playing ? Symbols.pause : Symbols.play,
      title: player.playing ? .loci("player.pause") : .loci("player.play"), size: size, symbolSize: 14
    ) { player.toggle() }
    .disabled(!player.canPlay)
    .contentTransition(.symbolEffect(.replace))
  }

  @ViewBuilder private var ground: some View {
    switch (place, opened) {
    case (.sidebar, false):
      shape.fill(hovering ? Palette.fill : .clear)
    case (.sidebar, true):
      shape.fill(Palette.canvas)
        .shadow(color: .black.opacity(0.1), radius: 10, y: 4)
        .overlay(shape.strokeBorder(Palette.line, lineWidth: Size.hairline))
    case (.corner, _):
      shape.fill(Palette.canvas)
        .shadow(color: .black.opacity(0.16), radius: 18, y: 8)
        .overlay(shape.strokeBorder(Palette.lineStrong, lineWidth: Size.hairline))
    }
  }

  private var shape: RoundedRectangle {
    let radius: CGFloat =
      switch (place, opened) {
      case (.corner, false): 22
      case (.corner, true): Radius.sheet
      case (.sidebar, _): Radius.group
      }
    return RoundedRectangle(cornerRadius: radius, style: .continuous)
  }

  private var padding: EdgeInsets {
    switch (place, opened) {
    case (.sidebar, false): EdgeInsets(top: 7, leading: Spacing.xs, bottom: 10, trailing: Spacing.xxs)
    case (.corner, false): EdgeInsets(top: 4, leading: 4, bottom: 4, trailing: 6)
    case (_, true): EdgeInsets(top: Spacing.s, leading: Spacing.s, bottom: 10, trailing: 10)
    }
  }

  private var coverSide: CGFloat { opened ? Size.playBarOpenCover : Size.playBarCover }

  private var timeline: Timeline {
    Timeline(
      length: player.length ?? episode.length ?? .zero, outline: nil,
      keyPoints: keyPoints?.value?.keyPoints?.points ?? [])
  }
}

/// Play and pause, the one amber button of the opened play bar.
private struct MainPlayButton: View {
  let player: Player

  var body: some View {
    Button {
      player.toggle()
    } label: {
      Image(systemName: player.playing ? Symbols.pause : Symbols.play)
        .font(.system(size: 15, weight: .semibold))
        .foregroundStyle(Palette.onAccent)
        .contentTransition(.symbolEffect(.replace))
        .frame(width: 36, height: 36)
        .background(Circle().fill(Palette.accent))
        .contentShape(Circle())
    }
    .buttonStyle(PressStyle())
    .disabled(!player.canPlay)
    .help(Text(player.playing ? .loci("player.pause") : .loci("player.play")))
    .accessibilityLabel(Text(player.playing ? .loci("player.pause") : .loci("player.play")))
  }
}

/// An episode's round cover, ringed by how far it has played.
private struct RingedCover: View {
  let episode: Item
  let share: Double

  var body: some View {
    SquareCover(item: episode, corner: Size.playBarCornerCover / 2)
      .frame(width: Size.playBarCornerCover, height: Size.playBarCornerCover)
      .padding(3)
      .overlay {
        Circle().stroke(Palette.fillStrong, lineWidth: 2)
        Circle().trim(from: 0, to: share)
          .stroke(Palette.accent, style: StrokeStyle(lineWidth: 2, lineCap: .round))
          .rotationEffect(.degrees(-90))
      }
      .contentShape(Circle())
  }
}

/// How much of an episode has played, as a hairline under the folded bar.
private struct PlayedLine: View {
  let share: Double

  var body: some View {
    GeometryReader { frame in
      Capsule().fill(Palette.accent).frame(width: frame.size.width * share)
    }
    .frame(height: 2)
    .background(Capsule().fill(Palette.fillStrong))
    .accessibilityHidden(true)
  }
}
