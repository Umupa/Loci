import AVFoundation
import LociModel
import UniformTypeIdentifiers

/// Plays one video or audio item and keeps the clock the rest of the page follows.
///
/// The clock starts where the reader left off, before anything has loaded, so the transcript and progress bar
/// show the right place at once. Where the reader is gets saved as they go: while playing, and on every pause
/// and jump.
@MainActor
@Observable
public final class Player {
  public enum Availability: Sendable {
    case waiting, ready, failed
  }

  public private(set) var availability = Availability.waiting
  public var canPlay: Bool { availability == .ready }
  public private(set) var time: Duration
  /// The current playback clock without triggering Observation tracking on every tick.
  @ObservationIgnored public private(set) var currentTime: Duration
  public private(set) var playing = false
  public private(set) var speed = PlaybackSpeed.normal
  /// Counts the jumps, so what follows the clock without reading every tick learns of each.
  public private(set) var jumps = 0
  /// From the media once it has loaded, or from the item until then.
  public private(set) var length: Duration?
  /// No picture to show yet, or only the sound is playing, so the cover stays up.
  public private(set) var soundOnly = true
  @ObservationIgnored private var streamsPicture = false
  public let engine = AVPlayer()
  @ObservationIgnored private var ticking: Any?
  @ObservationIgnored private var watching: NSKeyValueObservation?
  @ObservationIgnored private var recovering: Task<Void, Never>?
  @ObservationIgnored private var ending: Task<Void, Never>?
  @ObservationIgnored private var savedAt = Duration.zero
  @ObservationIgnored private var finished = false
  @ObservationIgnored public var remember: (Duration) -> Void = { _ in }
  @ObservationIgnored public var reachedEnd: () -> Void = {}
  /// Runs once the media has played to its very end.
  @ObservationIgnored public var ended: () -> Void = {}
  /// Asks the host for a fresh address after the site's one stopped working.
  @ObservationIgnored public var refresh: () async -> PlayerSource? = { nil }
  /// Set while only the key points play; playback skips between them and stops after the last.
  @ObservationIgnored public var only: KeyPointPlayback?
  /// What reads the bytes of media on another Mac. The asset holds its reader weakly, so the player keeps it.
  @ObservationIgnored private var ranged: RangedMedia?

  public init(start: Duration, length: Duration?) {
    time = start
    currentTime = start
    self.length = length
  }

  /// Starts from where the clock is. A stream with headers sends them with every request.
  public func load(_ source: PlayerSource) {
    load(source, refreshing: false)
  }

  private func load(_ source: PlayerSource, refreshing: Bool) {
    recovering?.cancel()
    recovering = nil
    let asset: AVURLAsset
    let canRefresh: Bool
    ranged = nil
    switch source {
    case .file(let file):
      asset = AVURLAsset(url: file.url)
      streamsPicture = source.showsPicture
      canRefresh = false
      engine.automaticallyWaitsToMinimizeStalling = false
    case .ranges(let media):
      ranged = media
      asset = media.asset()
      streamsPicture = source.showsPicture
      canRefresh = false
      engine.automaticallyWaitsToMinimizeStalling = false
    case .online(let stream):
      asset = AVURLAsset(url: stream.url, options: ["AVURLAssetHTTPHeaderFieldsKey": stream.headers])
      streamsPicture = source.showsPicture
      canRefresh = !refreshing
      engine.automaticallyWaitsToMinimizeStalling = true
    }
    availability = .ready
    let item = AVPlayerItem(asset: asset)
    engine.replaceCurrentItem(with: item)
    engine.seek(to: Self.cmTime(time), toleranceBefore: .zero, toleranceAfter: .zero)
    if ticking == nil {
      ticking = engine.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 4), queue: nil) {
        [weak self] moment in
        MainActor.assumeIsolated { self?.tick(moment) }
      }
    }
    soundOnly = true
    watching = item.observe(\.status, options: [.initial, .new]) { [weak self] item, _ in
      let id = ObjectIdentifier(item)
      let failed = item.status == .failed
      let ready = item.status == .readyToPlay
      let seconds = item.duration.seconds
      MainActor.assumeIsolated {
        self?.settled(id, failed: failed, ready: ready, seconds: seconds, canRefresh: canRefresh)
      }
    }
    ending?.cancel()
    ending = Task { [weak self] in
      for await _ in NotificationCenter.default.notifications(
        named: AVPlayerItem.didPlayToEndTimeNotification, object: item)
      {
        self?.ended()
        return
      }
    }
    if playing { engine.rate = Float(speed.rawValue) }
  }

  public func toggle() {
    playing ? pause() : play()
  }

  public func play() {
    guard canPlay else { return }
    playing = true
    engine.rate = Float(speed.rawValue)
  }

  public func pause() {
    playing = false
    engine.pause()
    save()
  }

  public func seek(to moment: Duration) {
    let end = length ?? moment
    let target = min(max(moment, .zero), end)
    time = target
    currentTime = target
    jumps += 1
    engine.seek(to: Self.cmTime(target), toleranceBefore: .zero, toleranceAfter: .zero)
    save()
  }

  public func skip(by distance: Duration) {
    seek(to: time + distance)
  }

  public func faster() { set(speed.faster) }
  public func slower() { set(speed.slower) }

  public func set(_ speed: PlaybackSpeed) {
    self.speed = speed
    if playing { engine.rate = Float(speed.rawValue) }
  }

  /// Shows the controls as playing with nothing loaded, for a snapshot of the page.
  public func showPlaying() {
    availability = .ready
    playing = true
  }

  /// Saves where the reader is and lets go of the media.
  public func close() {
    save()
    engine.pause()
    if let ticking { engine.removeTimeObserver(ticking) }
    ticking = nil
    watching = nil
    recovering?.cancel()
    recovering = nil
    ending?.cancel()
    ending = nil
    engine.replaceCurrentItem(with: nil)
    playing = false
    availability = .waiting
  }

  private func tick(_ moment: CMTime) {
    guard moment.isNumeric, engine.currentItem != nil else { return }
    let next = Duration.milliseconds(Int(moment.seconds * 1000))
    time = next
    currentTime = next
    if playing, abs((next - savedAt).components.seconds) >= 10 { save() }
    if playing, let only {
      switch only.step(at: time) {
      case .stay: break
      case .jump(let start): seek(to: start)
      case .stop: pause()
      }
    }
    if let length, time >= length - .seconds(1), !finished {
      finished = true
      reachedEnd()
    }
  }

  private func settled(_ id: ObjectIdentifier, failed: Bool, ready: Bool, seconds: Double, canRefresh: Bool) {
    guard engine.currentItem.map(ObjectIdentifier.init) == id else { return }
    if seconds.isFinite, seconds > 0 { length = .milliseconds(Int(seconds * 1000)) }
    if ready { soundOnly = !streamsPicture }
    guard failed else { return }
    guard canRefresh else {
      failedToPlay()
      return
    }
    guard recovering == nil else { return }
    recovering = Task { [weak self, refresh] in
      let fresh = await refresh()
      guard !Task.isCancelled, let self else { return }
      recovering = nil
      if let fresh {
        load(fresh, refreshing: true)
      } else {
        failedToPlay()
      }
    }
  }

  private func failedToPlay() {
    availability = .failed
    pause()
  }

  private func save() {
    savedAt = time
    remember(time)
  }

  private static func cmTime(_ duration: Duration) -> CMTime {
    CMTime(value: CMTimeValue(duration.roundedMilliseconds), timescale: 1000)
  }
}
