import LociModel
import LociReaderKit
import SwiftUI

extension View {
  /// Shows the picture of a video left while playing in a corner over the pages, and tells the system what plays.
  /// `open` brings an item's page to the front.
  func nowPlaying(
    _ nowPlaying: NowPlaying, items: [Item], front: EntityID?, open: @escaping (EntityID) -> Void
  ) -> some View {
    modifier(NowPlayingLayer(nowPlaying: nowPlaying, items: items, front: front, open: open))
  }
}

private struct NowPlayingLayer: ViewModifier {
  @Environment(\.covers) private var covers
  @Environment(\.standIns) private var standIns
  let nowPlaying: NowPlaying
  let items: [Item]
  let front: EntityID?
  let open: (EntityID) -> Void
  @State private var system: SystemNowPlaying?
  @State private var jobs: Feed<[Job]>?

  private var dockVisible: Bool {
    guard front == nil, let active = jobs?.value else { return false }
    return TaskDock.arrange(active) != nil
  }

  func body(content: Content) -> some View {
    let picture = nowPlaying.picture(front: front)
    content
      .overlay {
        if picture != .none, let item = nowPlaying.item,
          let player = nowPlaying.player
        {
          VideoCorner(
            item: item, player: player, inSystem: picture == .system,
            bottomClearance: dockVisible ? TaskDock.room : 0, open: { open(item.id) },
            close: nowPlaying.togglePicture, handOver: nowPlaying.handOver(toSystem:)
          )
          .transition(.scale(scale: 0.85, anchor: .bottomTrailing).combined(with: .opacity))
        }
      }
      .animation(Motion.standard, value: picture)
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

/// The play bar while anything plays, opening `open` with its page.
struct PlayingBar: View {
  let nowPlaying: NowPlaying
  let front: EntityID?
  let open: (EntityID) -> Void

  var body: some View {
    let shown = nowPlaying.showsBar(front: front)
    Group {
      if shown, let item = nowPlaying.item, let player = nowPlaying.player {
        PlayBar(
          item: item, player: player, onItsPage: front == item.id,
          picture: item.isVideo ? { nowPlaying.togglePicture() } : nil, open: { open(item.id) },
          stop: { nowPlaying.stop() }
        )
        .id(item.id)
        .transition(.move(edge: .bottom).combined(with: .opacity))
      }
    }
    .animation(Motion.fold, value: shown)
  }
}
