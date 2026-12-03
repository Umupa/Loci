import AVFoundation
import LociModel
import LociReaderKit
import MediaPlayer
import SwiftUI

/// The podcast playing on the phone, kept across every page: the Mac's own player under it, the episode's place
/// saved on the Mac as it plays, and the system's lock screen and Control Center showing it and taking its
/// play, pause and skip. Once it has played to its end it stops and is gone.
@MainActor
@Observable
final class Listening {
  private(set) var item: Item?
  private(set) var player: Player?
  private var handOver: ListenTrouble?
  @ObservationIgnored private let host: any LociModel.Host
  @ObservationIgnored private var system: ListeningSystem?

  init(host: any LociModel.Host) {
    self.host = host
  }

  /// Starts the episode at `place`, otherwise where the person left off. The episode shows at once; it plays once
  /// the Mac has said where it was left. The same episode again keeps playing.
  func listen(to item: Item, at place: Locator? = nil) async {
    if self.item?.id == item.id, let player {
      if case .item(_, .time(let span)) = place { player.seek(to: span.start) }
      player.play()
      return
    }
    player?.close()
    player = nil
    handOver = nil
    self.item = item
    let start = await startTime(of: item, asked: place)
    guard self.item?.id == item.id, !Task.isCancelled else { return }
    let player = Player(start: start, length: item.length)
    player.remember = { [host, id = item.id] time in
      guard let span = try? TimeSpan(start: time) else { return }
      Task { _ = try? await host.run(SaveReadingPosition(content: .item(id), position: .item(id, .time(span)))) }
    }
    player.reachedEnd = { [host, id = item.id] in Task { _ = try? await host.run(MarkRead(content: .item(id))) } }
    player.ended = { [weak self] in self?.stop() }
    player.refresh = { [host, id = item.id] in
      guard let playback = try? await host.run(ReadPlayback(item: id, refresh: true)) else { return nil }
      return await PlayerSource.of(playback, item: id, on: host)
    }
    self.player = player
    ListeningSystem.takeSound()
    system = ListeningSystem(listening: self, host: host)
    switch await ListenSource.choose(for: item.id, on: host) {
    case .success(let source):
      player.load(source)
      player.play()
    case .failure(let trouble):
      handOver = trouble
    }
  }

  /// Why the episode is not playing: neither the Mac nor this device could hand it over, or what they handed over
  /// would not play. `nil` while it plays or is on its way.
  var trouble: ListenTrouble? {
    handOver ?? (player?.availability == .failed ? .wouldNotPlay : nil)
  }

  /// The episode as playing `at` that far in, with nothing loaded, for a gallery of the screens.
  func show(_ item: Item, at time: Duration) {
    let player = Player(start: time, length: item.length)
    player.showPlaying()
    self.item = item
    self.player = player
  }

  /// The episode with nothing to play yet, as while the Mac says where it was left, for a gallery of the screens.
  func show(_ item: Item) {
    self.item = item
    player = nil
  }

  func stop() {
    player?.close()
    player = nil
    item = nil
    handOver = nil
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

/// Why an episode is not playing.
enum ListenTrouble: Hashable, Error {
  /// The Mac cannot be reached, and the episode is not kept on this device.
  case macAway
  /// The Mac could not hand the episode over, for the reason it gives.
  case macSays(String)
  /// What was handed over would not play.
  case wouldNotPlay
}

/// Where an episode plays from on the phone: a copy kept on this device first, so it plays with the Mac offline;
/// then as the Mac has it.
@MainActor
enum ListenSource {
  static func choose(for item: EntityID, on host: any LociModel.Host) async -> Result<PlayerSource, ListenTrouble> {
    if let file = await host.localFile(.media(item)) { return .success(.file(file)) }
    let playback: Playback
    do throws(HostError) {
      playback = try await host.run(ReadPlayback(item: item))
    } catch .offline {
      return .failure(.macAway)
    } catch .invalidRequest(let reason) {
      return .failure(.macSays(reason))
    } catch {
      return .failure(.wouldNotPlay)
    }
    guard let source = await PlayerSource.of(playback, item: item, on: host) else { return .failure(.wouldNotPlay) }
    return .success(source)
  }
}

extension EnvironmentValues {
  @Entry var listening: Listening?
}
