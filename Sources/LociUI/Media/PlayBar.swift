import LociModel
import LociReaderKit
import SwiftUI

/// What plays, on a card of its own under the page wherever the window goes, as a music player has it: what it is
/// at one end, its controls and how far it has got in the middle, speed and stop at the other. Only the leaves that
/// show the time follow the clock.
struct PlayBar: View {
  let item: Item
  let player: Player
  /// The page in front is this item's, so there is nowhere to go from here.
  let onItsPage: Bool
  /// Shows or hides the picture of a video; `nil` for a podcast.
  let picture: (() -> Void)?
  let open: () -> Void
  let stop: () -> Void
  @State private var keyPoints: Feed<KeyPointsPage>?
  @State private var media: Feed<MediaPage>?
  @State private var width: CGFloat = 800

  private var tight: Bool { width < 620 }

  var body: some View {
    let timeline = timeline
    HStack(spacing: Spacing.m) {
      PlayBarTitle(item: item, player: player, timeline: timeline, onItsPage: onItsPage, open: open)
        .frame(
          minWidth: tight ? nil : Size.playBarTitle, maxWidth: Self.titleRoom(in: width, tight: tight),
          alignment: .leading)
      transport
      if tight {
        RemainingLeaf(player: player, length: timeline.length)
      } else {
        ElapsedLeaf(player: player)
        ScrubberLeaf(player: player, timeline: timeline)
        RemainingLeaf(player: player, length: timeline.length)
      }
      HStack(spacing: 2) {
        SpeedChip(player: player)
        if let picture {
          BarButton(
            symbol: Symbols.pictureInPicture, title: .loci("player.pictureInPicture"), action: picture)
        }
        BarButton(symbol: Symbols.cancel, title: .loci("player.close"), action: stop)
      }
    }
    .padding(.leading, 10)
    .padding(.trailing, Spacing.s)
    .frame(height: Size.playBar)
    .onGeometryChange(for: CGFloat.self, of: \.size.width) { width = $0 }
    .overlay(alignment: .top) { if tight { LineLeaf(player: player, length: timeline.length) } }
    .pageCard()
    .subscribing(ItemKeyPoints(item: item.id), into: $keyPoints)
    .subscribing(ItemMedia(item: item.id), into: $media)
  }

  /// The most the title takes: a share of a wide bar, so a title that fits is never cut short, and all that is left
  /// of a tight one.
  static func titleRoom(in width: CGFloat, tight: Bool) -> CGFloat {
    tight ? .infinity : max(Size.playBarTitle, width * 0.32)
  }

  private var transport: some View {
    HStack(spacing: Spacing.xxs) {
      RoundIconButton(symbol: Symbols.back15, title: .loci("player.skipBack"), size: 28, symbolSize: 14, muted: true) {
        player.skip(by: .seconds(-15))
      }
      PlayToggle(player: player, size: Size.playBarButton) { player.toggle() }
      RoundIconButton(
        symbol: Symbols.forward30, title: .loci("player.skipForward"), size: 28, symbolSize: 14, muted: true
      ) {
        player.skip(by: .seconds(30))
      }
    }
  }

  private var timeline: Timeline {
    Timeline(
      length: player.length ?? item.length ?? .zero, outline: media?.value?.outline,
      keyPoints: keyPoints?.value?.keyPoints?.points ?? [])
  }
}

/// The cover, the title, and under it the chapter playing or where the item comes from.
private struct PlayBarTitle: View {
  let item: Item
  let player: Player
  let timeline: Timeline
  let onItsPage: Bool
  let open: () -> Void

  var body: some View {
    Button(action: open) {
      HStack(spacing: 10) {
        SquareCover(item: item, corner: Radius.thumbnail, edge: Size.playBarCover)
          .frame(width: Size.playBarCover, height: Size.playBarCover)
          .overlay(
            RoundedRectangle(cornerRadius: Radius.thumbnail, style: .continuous)
              .strokeBorder(Palette.lineStrong, lineWidth: Size.hairline))
        VStack(alignment: .leading, spacing: 2) {
          Text(verbatim: item.title).font(Typography.bodyEmphasis).foregroundStyle(Palette.ink)
          Text(verbatim: timeline.chapter(at: player.time)?.title ?? item.sourceName ?? "")
            .font(Typography.caption).foregroundStyle(Palette.inkMuted)
        }
        .lineLimit(1)
      }
      .contentShape(Rectangle())
    }
    .buttonStyle(PressStyle())
    .disabled(onItsPage)
    .help(Text(verbatim: item.title))
    .accessibilityLabel(Text(.loci("player.openEpisode")))
  }
}

/// Play and pause: the one amber button of whatever it stands in.
struct PlayToggle: View {
  let player: Player
  let size: CGFloat
  let toggle: () -> Void

  var body: some View {
    let title: LocalizedStringResource = player.playing ? .loci("player.pause") : .loci("player.play")
    Button(action: toggle) {
      Image(systemName: player.playing ? Symbols.pause : Symbols.play)
        .font(.system(size: size * 0.42, weight: .semibold))
        .foregroundStyle(Palette.Primary.label)
        .contentTransition(.symbolEffect(.replace))
        .frame(width: size, height: size)
        .background(Circle().fill(Palette.Primary.fill))
        .contentShape(Circle())
    }
    .buttonStyle(PressStyle())
    .disabled(!player.canPlay)
    .help(Text(title))
    .accessibilityLabel(Text(title))
  }
}

private struct ScrubberLeaf: View {
  let player: Player
  let timeline: Timeline

  var body: some View {
    Scrubber(timeline: timeline, time: player.time, onlyKeyPoints: player.only != nil, seek: player.seek)
  }
}

private struct ElapsedLeaf: View {
  let player: Player

  var body: some View {
    Text(verbatim: MediaTime.text(player.time)).modifier(ClockWords())
  }
}

private struct RemainingLeaf: View {
  let player: Player
  let length: Duration

  var body: some View {
    Text(verbatim: MediaTime.remaining(at: player.time, of: length)).modifier(ClockWords())
  }
}

private struct ClockWords: ViewModifier {
  func body(content: Content) -> some View {
    content.font(Typography.clock).foregroundStyle(Palette.inkMuted).fixedSize()
  }
}

/// How far the item has got, along the top of a bar too narrow for the scrubber.
private struct LineLeaf: View {
  let player: Player
  let length: Duration

  var body: some View {
    GeometryReader { frame in
      Rectangle().fill(Palette.Active.fill)
        .frame(width: frame.size.width * Timeline.share(player.time, of: length))
    }
    .frame(height: 2)
    .accessibilityHidden(true)
  }
}
