import LociModel
import SwiftUI

/// The episode playing, in the bottom corner of the window wherever it goes. At rest it is a small capsule:
/// the cover, which brings the episode back, and play or pause in a ring of how far it has got. Under the
/// pointer it opens out to the left into the title, the skips, the speed and closing, which stops the sound.
struct PlayBar: View {
  let episode: Item
  let player: Player
  let open: () -> Void
  let close: () -> Void
  /// Opened out from the start, as a snapshot shows it.
  var opened = false
  @Environment(\.reducesMotion) private var reduceMotion
  @State private var hovering = false
  @State private var out = false

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
    HStack(spacing: Spacing.s) {
      Button(action: open) {
        HStack(spacing: Spacing.s) {
          SquareCover(item: episode, corner: Radius.thumbnail)
            .frame(width: Size.playBarCover, height: Size.playBarCover)
            .overlay(
              RoundedRectangle(cornerRadius: Radius.thumbnail, style: .continuous)
                .strokeBorder(Palette.lineStrong, lineWidth: Size.hairline))
          if out {
            VStack(alignment: .leading, spacing: 2) {
              Text(verbatim: episode.title)
                .font(Typography.bodyEmphasis)
                .foregroundStyle(Palette.ink)
              if let show = episode.site ?? episode.authors.first {
                Text(verbatim: show).font(Typography.caption).foregroundStyle(Palette.inkMuted)
              }
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            .transition(.opacity)
          }
        }
        .contentShape(Rectangle())
      }
      .buttonStyle(PressStyle())
      .help(Text(verbatim: episode.title))
      HStack(spacing: 2) {
        if out {
          RoundIconButton(symbol: Symbols.back15, title: .loci("player.skipBack"), symbolSize: 15) {
            player.skip(by: .seconds(-15))
          }
          .transition(.opacity)
        }
        RoundIconButton(
          symbol: player.playing ? Symbols.pause : Symbols.play,
          title: player.playing ? .loci("player.pause") : .loci("player.play"), size: 36, symbolSize: 17
        ) { player.toggle() }
        .disabled(!player.canPlay)
        .contentTransition(.symbolEffect(.replace))
        .background { if !out { PlayedRing(share: share).transition(.opacity) } }
        if out {
          RoundIconButton(symbol: Symbols.forward30, title: .loci("player.skipForward"), symbolSize: 15) {
            player.skip(by: .seconds(30))
          }
          .transition(.opacity)
        }
      }
      if out {
        SpeedChip(player: player).transition(.opacity)
        RoundIconButton(symbol: Symbols.cancel, title: .loci("player.close"), size: 26, symbolSize: 11, action: close)
          .transition(.opacity)
      }
    }
    .padding(.leading, Spacing.xs)
    .padding(.trailing, out ? Spacing.s : Spacing.xs)
    .frame(maxWidth: out ? Size.playBar.width : nil, minHeight: Size.playBar.height)
    .fixedSize(horizontal: !out, vertical: false)
    .overlay(alignment: .bottom) {
      if out { PlayedLine(share: share).padding(.horizontal, Radius.card).transition(.opacity) }
    }
    .background(Palette.canvas.opacity(0.94), in: shape)
    .glassEffect(.regular, in: shape)
    .shadow(color: .black.opacity(0.12), radius: 16, y: 8)
    .onHover { hovering = $0 }
    .task(id: hovering || opened) {
      if !(hovering || opened) { try? await Task.sleep(for: .milliseconds(450)) }
      guard !Task.isCancelled else { return }
      withAnimation(reduceMotion ? nil : Motion.standard) { out = hovering || opened }
    }
  }

  private var share: Double {
    guard let length = player.length ?? episode.length, length > .zero else { return 0 }
    return min(max(Double(player.time.roundedMilliseconds) / Double(length.roundedMilliseconds), 0), 1)
  }
}

/// How much of an episode has played, as a ring around play and pause while the bar is at rest.
private struct PlayedRing: View {
  let share: Double

  var body: some View {
    ZStack {
      Circle().stroke(Palette.fillStrong, lineWidth: 2)
      Circle()
        .trim(from: 0, to: share)
        .stroke(Palette.accent, style: StrokeStyle(lineWidth: 2, lineCap: .round))
        .rotationEffect(.degrees(-90))
    }
    .padding(1)
    .accessibilityHidden(true)
  }
}

/// How much of an episode has played, as a hairline along the bar's foot.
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
