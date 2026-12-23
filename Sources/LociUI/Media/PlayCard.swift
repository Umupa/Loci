import LociModel
import LociReaderKit
import SwiftUI

/// Where the play bar sits in the window, so the floating control card opens cleanly beside or above it.
struct PlayBarAnchor: Equatable {
  let place: PlayBar.Place
  let bounds: Anchor<CGRect>

  static func == (left: PlayBarAnchor, right: PlayBarAnchor) -> Bool {
    left.place == right.place
  }
}

struct PlayBarAnchorKey: PreferenceKey {
  static let defaultValue: PlayBarAnchor? = nil

  static func reduce(value: inout PlayBarAnchor?, nextValue: () -> PlayBarAnchor?) {
    value = value ?? nextValue()
  }
}

/// The floating glass playback card opened from the play bar: wide enough for Chinese titles, a full
/// progress scrubber with chapters and key points, centered skips with unobstructed speed control, and a
/// clear distinction between collapsing the card and stopping playback. Time observation is isolated in leaf
/// views so the card header and cover never rebuild at 4Hz.
struct PlayCard: View {
  let episode: Item
  let player: Player
  let openEpisode: () -> Void
  let closeCard: () -> Void
  let stop: () -> Void
  @State private var keyPoints: Feed<KeyPointsPage>?
  @State private var media: Feed<MediaPage>?

  var body: some View {
    let line = timeline
    VStack(alignment: .leading, spacing: 0) {
      header(timeline: line)
      PlayCardProgressLeaf(player: player, timeline: line)
        .padding(.top, Spacing.s)
      transport
        .padding(.top, Spacing.s)
    }
    .padding(Spacing.m)
    .subscribing(ItemKeyPoints(item: episode.id), into: $keyPoints)
    .subscribing(ItemMedia(item: episode.id), into: $media)
  }

  private func header(timeline: Timeline) -> some View {
    HStack(alignment: .top, spacing: Spacing.s) {
      Button(action: goToEpisode) {
        SquareCover(item: episode, corner: Radius.cover)
          .frame(width: Size.playBarCardCover, height: Size.playBarCardCover)
          .overlay(
            RoundedRectangle(cornerRadius: Radius.cover, style: .continuous)
              .strokeBorder(Palette.lineStrong, lineWidth: Size.hairline)
          )
          .opacity(player.playing ? 1 : 0.78)
      }
      .buttonStyle(PressStyle())
      .help(Text(.loci("player.openEpisode")))
      .accessibilityLabel(Text(.loci("player.openEpisode")))
      Button(action: goToEpisode) {
        VStack(alignment: .leading, spacing: 3) {
          Text(verbatim: episode.title)
            .font(Typography.bodyEmphasis)
            .foregroundStyle(Palette.ink)
            .lineLimit(2)
            .fixedSize(horizontal: false, vertical: true)
          PlayCardSubtitleLeaf(episode: episode, player: player, timeline: timeline)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      RoundIconButton(
        symbol: Symbols.openOut, title: .loci("player.openEpisode"), size: 26, symbolSize: 12, muted: true,
        action: goToEpisode)
    }
  }

  private var transport: some View {
    ZStack {
      HStack(spacing: Spacing.xs) {
        RoundIconButton(symbol: Symbols.back15, title: .loci("player.skipBack"), size: 30, symbolSize: 15) {
          player.skip(by: .seconds(-15))
        }
        MainPlayButton(player: player)
        RoundIconButton(symbol: Symbols.forward30, title: .loci("player.skipForward"), size: 30, symbolSize: 15) {
          player.skip(by: .seconds(30))
        }
      }
      HStack {
        SpeedChip(player: player)
        Spacer(minLength: 0)
        RoundIconButton(
          symbol: Symbols.cancel, title: .loci("player.close"), size: 28, symbolSize: 12, muted: true
        ) {
          closeCard()
          stop()
        }
      }
    }
  }

  private func goToEpisode() {
    closeCard()
    openEpisode()
  }

  private var timeline: Timeline {
    Timeline(
      length: player.length ?? episode.length ?? .zero, outline: media?.value?.outline,
      keyPoints: keyPoints?.value?.keyPoints?.points ?? [])
  }
}

private struct PlayCardProgressLeaf: View {
  let player: Player
  let timeline: Timeline

  var body: some View {
    VStack(spacing: 0) {
      Scrubber(timeline: timeline, time: player.time, seek: player.seek)
      HStack {
        Text(verbatim: MediaTime.text(player.time))
        Spacer(minLength: 0)
        Text(verbatim: MediaTime.remaining(at: player.time, of: timeline.length))
      }
      .font(.system(size: 11).monospacedDigit())
      .foregroundStyle(Palette.inkMuted)
    }
  }
}

private struct PlayCardSubtitleLeaf: View {
  let episode: Item
  let player: Player
  let timeline: Timeline

  var body: some View {
    if let subtitle {
      Text(verbatim: subtitle)
        .font(.system(size: 12))
        .foregroundStyle(Palette.inkMuted)
        .lineLimit(1)
    }
  }

  private var subtitle: String? {
    let show = episode.site ?? episode.authors.first
    let chapter = timeline.chapter(at: player.time)?.title
    switch (show, chapter) {
    case (let show?, let chapter?): return "\(show) · \(chapter)"
    case (let show?, nil): return show
    case (nil, let chapter?): return chapter
    case (nil, nil):
      guard timeline.length > .zero else { return nil }
      return timeline.length.formatted(.units(allowed: [.hours, .minutes, .seconds], width: .abbreviated))
    }
  }
}

/// Play and pause, the one amber button of the floating play card.
private struct MainPlayButton: View {
  let player: Player

  var body: some View {
    Button {
      player.toggle()
    } label: {
      Image(systemName: player.playing ? Symbols.pause : Symbols.play)
        .font(.system(size: 16, weight: .semibold))
        .foregroundStyle(Palette.onAccent)
        .contentTransition(.symbolEffect(.replace))
        .frame(width: 38, height: 38)
        .background(Circle().fill(Palette.accent))
        .contentShape(Circle())
    }
    .buttonStyle(PressStyle())
    .disabled(!player.canPlay)
    .help(Text(player.playing ? .loci("player.pause") : .loci("player.play")))
    .accessibilityLabel(Text(player.playing ? .loci("player.pause") : .loci("player.play")))
  }
}

/// Presents `PlayCard` above or beside the play bar, dismissed by clicking outside or pressing Escape.
private struct PlayCardHost: ViewModifier {
  @Environment(\.standIns) private var standIns
  @Environment(\.reducesMotion) private var reduceMotion
  let nowPlaying: NowPlaying
  let front: EntityID?
  let openEpisode: (EntityID) -> Void

  private var isExpanded: Bool {
    nowPlaying.presentation(front: front) == .bar && (nowPlaying.barOpen || standIns?.playBarOpened == true)
  }

  func body(content: Content) -> some View {
    content
      .overlay {
        if isExpanded {
          Color.black.opacity(0.001)
            .ignoresSafeArea()
            .contentShape(Rectangle())
            .onTapGesture(perform: close)
        }
      }
      .overlayPreferenceValue(PlayBarAnchorKey.self) { anchor in
        GeometryReader { proxy in
          if isExpanded, let item = nowPlaying.item, let player = nowPlaying.player, let anchor {
            let rect = proxy[anchor.bounds]
            let shape = RoundedRectangle(cornerRadius: Radius.importSheet, style: .continuous)
            let x =
              anchor.place == .sidebar
              ? min(rect.maxX + Spacing.s, max(proxy.size.width - Size.playBarCard - Spacing.m, Spacing.m))
              : min(rect.minX, max(proxy.size.width - Size.playBarCard - Spacing.m, Spacing.m))
            let bottomInset =
              anchor.place == .sidebar
              ? max(proxy.size.height - rect.maxY, Spacing.m)
              : max(proxy.size.height - rect.minY + Spacing.xs, Spacing.m)
            PlayCard(
              episode: item, player: player, openEpisode: { openEpisode(item.id) }, closeCard: close,
              stop: nowPlaying.stop
            )
            .frame(width: Size.playBarCard)
            .modifier(PlayCardShell(shape: shape, snapshot: standIns != nil))
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
            .padding(.leading, x)
            .padding(.bottom, bottomInset)
            .transition(
              reduceMotion
                ? .opacity
                : .scale(scale: 0.92, anchor: .bottomLeading).combined(with: .opacity))
          }
        }
      }
      .animation(reduceMotion ? nil : Motion.standard, value: isExpanded)
      .onKeyPress(.escape) {
        guard isExpanded else { return .ignored }
        close()
        return .handled
      }
      .onChange(of: nowPlaying.presentation(front: front) == .bar) { _, bar in
        if !bar { nowPlaying.closeBar() }
      }
  }

  private func close() {
    withAnimation(reduceMotion ? nil : Motion.quick) { nowPlaying.closeBar() }
  }
}

private struct PlayCardShell: ViewModifier {
  let shape: RoundedRectangle
  let snapshot: Bool

  func body(content: Content) -> some View {
    if snapshot {
      content
        .background(shape.fill(Palette.menuFace))
        .overlay(shape.strokeBorder(Palette.lineStrong, lineWidth: Size.hairline))
        .background { SoftShadow(shape: shape, opacity: 0.18, radius: 26, y: 16) }
    } else {
      content.glassPanel(in: shape)
    }
  }
}

extension View {
  /// Floats `PlayCard` beside or above the active `PlayBar` anchor when expanded.
  func playCard(
    nowPlaying: NowPlaying, front: EntityID?, openEpisode: @escaping (EntityID) -> Void
  ) -> some View {
    modifier(PlayCardHost(nowPlaying: nowPlaying, front: front, openEpisode: openEpisode))
  }
}
