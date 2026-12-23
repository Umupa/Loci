import LociModel
import LociReaderKit
import SwiftUI

extension View {
  /// Shows what plays in the window over the pages: the play bar in the lower leading corner when
  /// `barInCorner`, the sidebar keeping it otherwise; a video left while playing in a corner; and tells the
  /// system about it. `open` brings an item's page to the front.
  func nowPlaying(
    _ nowPlaying: NowPlaying, items: [Item], front: EntityID?, barInCorner: Bool,
    open: @escaping (EntityID) -> Void
  ) -> some View {
    modifier(
      NowPlayingLayer(nowPlaying: nowPlaying, items: items, front: front, barInCorner: barInCorner, open: open))
  }
}

private struct NowPlayingLayer: ViewModifier {
  @Environment(\.covers) private var covers
  @Environment(\.standIns) private var standIns
  let nowPlaying: NowPlaying
  let items: [Item]
  let front: EntityID?
  let barInCorner: Bool
  let open: (EntityID) -> Void
  @State private var system: SystemNowPlaying?
  @State private var jobs: Feed<[Job]>?

  private var dockVisible: Bool {
    guard front == nil, let active = jobs?.value else { return false }
    let known = Set(items.map(\.id))
    return TaskDock.arrange(active.filter { known.contains($0.item) }) != nil
  }

  func body(content: Content) -> some View {
    let presentation = nowPlaying.presentation(front: front)
    content
      .overlay(alignment: .bottomLeading) {
        if barInCorner {
          PlayingBar(nowPlaying: nowPlaying, front: front, place: .corner, open: open).padding(Spacing.m)
        }
      }
      .overlay {
        if presentation == .corner || presentation == .system, let item = nowPlaying.item,
          let player = nowPlaying.player
        {
          VideoCorner(
            item: item, player: player, inSystem: presentation == .system,
            bottomClearance: dockVisible ? TaskDock.room : 0, open: { open(item.id) },
            close: nowPlaying.stop, handOver: nowPlaying.handOver(toSystem:)
          )
          .transition(.scale(scale: 0.85, anchor: .bottomTrailing).combined(with: .opacity))
        }
      }
      .animation(Motion.standard, value: presentation)
      .subscribing(AllJobs(), into: $jobs)
      .onAppear {
        guard system == nil else { return }
        system = SystemNowPlaying(following: nowPlaying) { [covers] in covers?.image(of: $0) }
      }
      .onDisappear {
        nowPlaying.stop()
        system?.end()
        system = nil
      }
      .onChange(of: items.map(\.id)) { playAsAsked() }
  }

  /// Plays what a snapshot asks for, a third of the way in, once the items have arrived.
  private func playAsAsked() {
    guard let id = standIns?.listening, nowPlaying.item == nil, let item = items.first(where: { $0.id == id })
    else { return }
    let player = Player(start: (item.length ?? .zero) * 0.33, length: item.length)
    nowPlaying.play(item, on: player)
    player.showPlaying()
  }
}

/// The play bar while an episode plays, opening `open` with the episode's page.
struct PlayingBar: View {
  let nowPlaying: NowPlaying
  let front: EntityID?
  let place: PlayBar.Place
  let open: (EntityID) -> Void

  var body: some View {
    let presentation = nowPlaying.presentation(front: front)
    Group {
      if presentation == .bar, let item = nowPlaying.item, let player = nowPlaying.player {
        PlayBar(
          episode: item, player: player, place: place, opened: nowPlaying.barOpen, toggleOpen: nowPlaying.toggleBar,
          open: { open(item.id) }
        )
        .id(item.id)
        .transition(
          place == .corner
            ? .scale(scale: 0.8, anchor: .bottomLeading).combined(with: .opacity)
            : .opacity.combined(with: .offset(y: 8)))
      }
    }
    .animation(Motion.standard, value: presentation)
  }
}
