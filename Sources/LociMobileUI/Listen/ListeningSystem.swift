import LociModel
import LociReaderKit
import MediaPlayer

#if canImport(UIKit)
  import AVFoundation
  import UIKit
#endif

/// The episode as the system shows it, on the lock screen and in Control Center, and the play, pause, skip and
/// seek the system sends back. The system moves the clock on by itself, so the card is sent again only when
/// playing starts or stops, or the place jumps.
@MainActor
final class ListeningSystem {
  private let listening: Listening
  private let center = MPNowPlayingInfoCenter.default()
  private var commands: [(MPRemoteCommand, Any)] = []
  private var artwork: MPMediaItemArtwork?

  init(listening: Listening, host: any LociModel.Host) {
    self.listening = listening
    listen()
    follow()
    if let item = listening.item {
      Task { [weak self] in
        guard let loaded = await CoverThumbnailCache.load(for: item, pixels: 640, from: host) else { return }
        let image = loaded.platformImage
        self?.artwork = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
        self?.show()
      }
    }
  }

  /// Lets the episode's sound go on with the screen locked or the app in the background.
  static func takeSound() {
    #if canImport(UIKit)
      try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio)
      try? AVAudioSession.sharedInstance().setActive(true)
    #endif
  }

  func end() {
    for (command, target) in commands { command.removeTarget(target) }
    commands = []
    center.nowPlayingInfo = nil
  }

  private func follow() {
    withObservationTracking {
      show()
    } onChange: { [weak self] in
      Task { @MainActor in self?.follow() }
    }
  }

  private func show() {
    guard let item = listening.item, let player = listening.player else {
      center.nowPlayingInfo = nil
      return
    }
    _ = player.jumps
    var info: [String: Any] = [
      MPMediaItemPropertyTitle: item.title,
      MPNowPlayingInfoPropertyElapsedPlaybackTime: Double(player.currentTime.roundedMilliseconds) / 1000,
      MPNowPlayingInfoPropertyPlaybackRate: player.playing ? player.speed.rawValue : 0,
    ]
    if let artist = item.site ?? item.authors.first { info[MPMediaItemPropertyArtist] = artist }
    if let length = player.length ?? item.length {
      info[MPMediaItemPropertyPlaybackDuration] = Double(length.roundedMilliseconds) / 1000
    }
    if let artwork { info[MPMediaItemPropertyArtwork] = artwork }
    center.nowPlayingInfo = info
  }

  private func listen() {
    let remote = MPRemoteCommandCenter.shared()
    remote.skipForwardCommand.preferredIntervals = [30]
    remote.skipBackwardCommand.preferredIntervals = [15]
    add(remote.playCommand) { $0.play() }
    add(remote.pauseCommand) { $0.pause() }
    add(remote.togglePlayPauseCommand) { $0.toggle() }
    add(remote.skipForwardCommand) { $0.skip(by: .seconds(30)) }
    add(remote.skipBackwardCommand) { $0.skip(by: .seconds(-15)) }
    let seek = remote.changePlaybackPositionCommand.addTarget { [weak self] event in
      guard let event = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
      let seconds = event.positionTime
      MainActor.assumeIsolated { self?.listening.player?.seek(to: .milliseconds(Int(seconds * 1000))) }
      return .success
    }
    commands.append((remote.changePlaybackPositionCommand, seek))
  }

  private func add(_ command: MPRemoteCommand, _ act: @escaping @MainActor (Player) -> Void) {
    let target = command.addTarget { [weak self] _ in
      MainActor.assumeIsolated {
        guard let player = self?.listening.player else { return .noSuchContent }
        act(player)
        return .success
      }
    }
    commands.append((command, target))
  }
}
