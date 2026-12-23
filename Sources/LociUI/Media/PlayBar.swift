import LociModel
import LociReaderKit
import SwiftUI

/// The episode playing, wherever the window goes: a fixed-height row at the foot of the sidebar, or its cover
/// and play button in the window's lower corner while the sidebar is folded. Clicking it opens the floating
/// control card beside it; clicking its cover opens the episode's page. Time-driven progress is isolated inside
/// small leaf views so `PlayBar.body` never rebuilds at 4Hz.
struct PlayBar: View {
  /// Where the bar sits, which sets its compact resting shape.
  enum Place: Equatable { case sidebar, corner }

  @Environment(\.standIns) private var standIns
  let episode: Item
  let player: Player
  let place: Place
  let opened: Bool
  let toggleOpen: () -> Void
  let open: () -> Void
  @State private var hovering = false

  private var active: Bool { opened || standIns?.playBarOpened == true }

  var body: some View {
    head
      .padding(padding)
      .overlay(alignment: .bottom) {
        if place == .sidebar {
          PlayBarLineLeaf(player: player, length: length)
            .padding(.horizontal, 8)
            .padding(.bottom, 4)
        }
      }
      .background { ground }
      .contentShape(shape)
      .anchorPreference(key: PlayBarAnchorKey.self, value: .bounds) { PlayBarAnchor(place: place, bounds: $0) }
      .onHover { hovering = $0 }
      .animation(Motion.quick, value: hovering)
      .animation(Motion.quick, value: active)
  }

  @ViewBuilder private var head: some View {
    if place == .corner {
      HStack(spacing: Spacing.xxs) {
        Button(action: toggleOpen) {
          PlayBarRingLeaf(episode: episode, player: player, length: length)
        }
        .buttonStyle(PressStyle())
        .help(Text(verbatim: episode.title))
        .accessibilityLabel(Text(active ? .loci("player.hideControls") : .loci("player.showControls")))
        if hovering && !active {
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
      HStack(spacing: 9) {
        Button(action: open) {
          SquareCover(item: episode, corner: Radius.small)
            .frame(width: Size.playBarCover, height: Size.playBarCover)
            .overlay(
              RoundedRectangle(cornerRadius: Radius.small, style: .continuous)
                .strokeBorder(Palette.lineStrong, lineWidth: Size.hairline)
            )
            .opacity(player.playing ? 1 : 0.75)
        }
        .buttonStyle(PressStyle())
        .help(Text(.loci("player.openEpisode")))
        .accessibilityLabel(Text(.loci("player.openEpisode")))
        Button(action: toggleOpen) {
          titles.contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(active ? .loci("player.hideControls") : .loci("player.showControls")))
        toggle(size: 28)
      }
    }
  }

  private var titles: some View {
    VStack(alignment: .leading, spacing: 1) {
      Text(verbatim: episode.title)
        .font(Typography.caption.weight(.semibold))
        .foregroundStyle(Palette.ink)
        .lineLimit(1)
      HStack(spacing: 4) {
        if let show = episode.site ?? episode.authors.first {
          Text(verbatim: show).lineLimit(1)
          Text(verbatim: "·").foregroundStyle(Palette.inkFaint)
        }
        PlayBarRemainingLeaf(player: player, length: length)
      }
      .font(.system(size: 11))
      .foregroundStyle(Palette.inkMuted)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  private func toggle(size: CGFloat) -> some View {
    RoundIconButton(
      symbol: player.playing ? Symbols.pause : Symbols.play,
      title: player.playing ? .loci("player.pause") : .loci("player.play"), size: size, symbolSize: 13
    ) { player.toggle() }
    .disabled(!player.canPlay)
    .contentTransition(.symbolEffect(.replace))
  }

  @ViewBuilder private var ground: some View {
    switch place {
    case .sidebar:
      RoundedRectangle(cornerRadius: Radius.group, style: .continuous)
        .fill(active || hovering ? Palette.fillStrong : Palette.fill.opacity(0.6))
        .overlay(
          RoundedRectangle(cornerRadius: Radius.group, style: .continuous)
            .strokeBorder(active ? Palette.lineStrong : Palette.line, lineWidth: Size.hairline)
        )
    case .corner:
      Capsule(style: .circular)
        .fill(Palette.canvas)
        .shadow(color: .black.opacity(0.16), radius: 18, y: 8)
        .overlay(Capsule(style: .circular).strokeBorder(Palette.lineStrong, lineWidth: Size.hairline))
    }
  }

  private var shape: AnyShape {
    place == .corner
      ? AnyShape(Capsule(style: .circular))
      : AnyShape(RoundedRectangle(cornerRadius: Radius.group, style: .continuous))
  }

  private var padding: EdgeInsets {
    place == .corner
      ? EdgeInsets(top: 4, leading: 4, bottom: 4, trailing: 6)
      : EdgeInsets(top: 8, leading: 8, bottom: 11, trailing: 8)
  }

  private var length: Duration {
    player.length ?? episode.length ?? .zero
  }
}

private struct PlayBarRemainingLeaf: View {
  let player: Player
  let length: Duration

  var body: some View {
    Text(verbatim: MediaTime.remaining(at: player.time, of: length))
      .monospacedDigit()
      .foregroundStyle(Palette.inkMuted)
      .fixedSize()
  }
}

private struct PlayBarRingLeaf: View {
  let episode: Item
  let player: Player
  let length: Duration

  var body: some View {
    let share = Timeline(length: length, outline: nil, keyPoints: []).share(player.time)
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

private struct PlayBarLineLeaf: View {
  let player: Player
  let length: Duration

  var body: some View {
    let share = Timeline(length: length, outline: nil, keyPoints: []).share(player.time)
    GeometryReader { frame in
      Capsule().fill(Palette.accent).frame(width: frame.size.width * share)
    }
    .frame(height: 2)
    .background(Capsule().fill(Palette.fillStrong))
    .accessibilityHidden(true)
  }
}
