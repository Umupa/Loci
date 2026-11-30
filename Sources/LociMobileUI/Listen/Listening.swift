import AVFoundation
import LociModel
import LociReaderKit
import MediaPlayer
import SwiftUI

/// The podcast playing on the phone, kept across every page: the Mac's own player under it, the episode's place
/// saved on the Mac as it plays, and the system's lock screen and Control Center showing it and taking its
/// play, pause and skip.
@MainActor
@Observable
final class Listening {
  private(set) var item: Item?
  private(set) var player: Player?
  @ObservationIgnored private let host: any LociModel.Host
  @ObservationIgnored private var system: ListeningSystem?

  init(host: any LociModel.Host) {
    self.host = host
  }

  /// Starts the episode at `place`, otherwise where the person left off. The same episode again keeps playing.
  func listen(to item: Item, at place: Locator? = nil) async {
    if self.item?.id == item.id, let player {
      if case .item(_, .time(let span)) = place { player.seek(to: span.start) }
      player.play()
      return
    }
    player?.close()
    let start = await startTime(of: item, asked: place)
    let player = Player(start: start, length: item.length)
    player.remember = { [host, id = item.id] time in
      guard let span = try? TimeSpan(start: time) else { return }
      Task { _ = try? await host.run(SaveReadingPosition(content: .item(id), position: .item(id, .time(span)))) }
    }
    player.reachedEnd = { [host, id = item.id] in Task { _ = try? await host.run(MarkRead(content: .item(id))) } }
    player.refresh = { [host, id = item.id] in
      guard let playback = try? await host.run(ReadPlayback(item: id, refresh: true)) else { return nil }
      return await PlayerSource.of(playback, item: id, on: host)
    }
    self.item = item
    self.player = player
    ListeningSystem.takeSound()
    system = ListeningSystem(listening: self, host: host)
    guard let source = await ListenSource.choose(for: item.id, on: host) else { return }
    player.load(source)
    player.play()
  }

  /// The episode as playing `at` that far in, with nothing loaded, for a gallery of the screens.
  func show(_ item: Item, at time: Duration) {
    let player = Player(start: time, length: item.length)
    player.showPlaying()
    self.item = item
    self.player = player
  }

  func stop() {
    player?.close()
    player = nil
    item = nil
    system?.end()
    system = nil
  }

  private func startTime(of item: Item, asked place: Locator?) async -> Duration {
    if case .item(_, .time(let span)) = place { return span.start }
    guard let state = try? await host.run(ReadReadingState(content: .item(item.id))), !state.finished,
      case .item(_, .time(let span)) = state.position
    else { return .zero }
    return span.start
  }
}

/// Where an episode plays from on the phone: a copy kept on this device first, so it plays with the Mac offline;
/// then as the Mac has it.
@MainActor
enum ListenSource {
  static func choose(for item: EntityID, on host: any LociModel.Host) async -> PlayerSource? {
    if let file = await host.localFile(.media(item)) { return .file(file) }
    guard let playback = try? await host.run(ReadPlayback(item: item)) else { return nil }
    return await PlayerSource.of(playback, item: item, on: host)
  }
}

extension EnvironmentValues {
  @Entry var listening: Listening?
}
