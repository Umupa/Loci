import AppKit
import Foundation
import LociModel
import Testing

@testable import LociUI

/// E-S1–E-S8: an episode's page, the play bar and a video in the corner; in light and dark.
@MainActor
@Suite(.serialized, .onStage)
struct EpisodeSnapshots {
  /// E-S2, E-S3, E-S5: the head, the chapters and the transcript in turns of talk, the sentence playing washed,
  /// each paragraph's translation under it, and the play bar below.
  @Test(arguments: Snapshot.Appearance.allCases)
  func episode(appearance: Snapshot.Appearance) async throws {
    let library = try SampleLibrary()
    try await LibrarySnapshots.shoot(
      "episode", library, at: LibrarySnapshots.reading(library.podcast.id), appearance: appearance,
      standIns: StandIns(moment: MediaMoment()), defaults: Self.defaults(.both))
  }

  /// E-S3: scrolled away from the sentence playing, with only the original showing.
  @Test(arguments: Snapshot.Appearance.allCases)
  func scrolledAway(appearance: Snapshot.Appearance) async throws {
    let library = try SampleLibrary()
    try await LibrarySnapshots.shoot(
      "episode-scrolled-away", library, at: LibrarySnapshots.reading(library.podcast.id), appearance: appearance,
      standIns: StandIns(moment: MediaMoment(scrolledAway: true, panelFolded: true)), defaults: Self.defaults(.original)
    )
  }

  /// Scrolled part way down in a window just wide enough for both columns: the transcript passes under the top bar's
  /// buttons, fading out before it reaches them.
  @Test(arguments: Snapshot.Appearance.allCases)
  func scrolledUnderTheTopBar(appearance: Snapshot.Appearance) async throws {
    let library = try SampleLibrary()
    try await LibrarySnapshots.shoot(
      "episode-under-bar", library, at: LibrarySnapshots.reading(library.podcast.id), appearance: appearance,
      standIns: StandIns(moment: MediaMoment(scrolledAway: true, panelFolded: true)),
      size: CGSize(width: 980, height: 440),
      defaults: Self.defaults(.both)
    ) { window in
      guard let root = window.contentView, let scroll = Self.tallest(in: root) else { return false }
      let target = CGPoint(x: 0, y: 130)
      if scroll.contentView.bounds.origin != target {
        scroll.contentView.scroll(to: target)
        scroll.reflectScrolledClipView(scroll.contentView)
      }
      return true
    }
  }

  /// E-S18: a transcript longer than the page keeps a thin scroller in sight beside it.
  @Test(arguments: Snapshot.Appearance.allCases)
  func aLongTranscriptKeepsItsScrollerInSight(appearance: Snapshot.Appearance) async throws {
    let library = try SampleLibrary()
    try await LibrarySnapshots.shoot(
      "episode-scroller", library, at: LibrarySnapshots.reading(library.podcast.id), appearance: appearance,
      standIns: StandIns(moment: MediaMoment(panelFolded: true)), size: CGSize(width: 980, height: 440),
      defaults: Self.defaults(.both))
  }

  /// Scrolled to the end, past the sentence playing: an arrow at the top points back up to it.
  @Test(arguments: Snapshot.Appearance.allCases)
  func scrolledPastThePlayingSentence(appearance: Snapshot.Appearance) async throws {
    let library = try SampleLibrary()
    try await LibrarySnapshots.shoot(
      "episode-back-up", library, at: LibrarySnapshots.reading(library.podcast.id), appearance: appearance,
      standIns: StandIns(moment: MediaMoment(scrolledAway: true, panelFolded: true)),
      size: CGSize(width: 980, height: Size.windowMinimum.height),
      defaults: Self.defaults(.both)
    ) { window in
      guard let root = window.contentView, let scroll = Self.tallest(in: root), let document = scroll.documentView
      else { return false }
      let end = CGPoint(x: 0, y: document.frame.height - scroll.contentView.bounds.height)
      if scroll.contentView.bounds.origin != end {
        scroll.contentView.scroll(to: end)
        scroll.reflectScrolledClipView(scroll.contentView)
      }
      return true
    }
  }

  /// The innermost scroll view holding the most, which on an episode's page is its transcript.
  static func tallest(in view: NSView) -> NSScrollView? {
    var found: [NSScrollView] = []
    func walk(_ view: NSView) {
      if let scroll = view as? NSScrollView,
        (scroll.documentView?.frame.height ?? 0) > scroll.contentView.bounds.height + 130
      {
        found.append(scroll)
      }
      view.subviews.forEach(walk)
    }
    walk(view)
    let innermost = found.filter { outer in !found.contains { $0 !== outer && $0.isDescendant(of: outer) } }
    return innermost.max { ($0.documentView?.frame.height ?? 0) < ($1.documentView?.frame.height ?? 0) }
  }

  /// E-S11–E-S15, O-S5: where the transcript goes with none yet, while it is recognized, before and while it is
  /// translated with the sentences translated so far under theirs, and when recognition waits for its model.
  @Test(arguments: [SampleEpisode.untranscribed, .recognizing, .untranslated, .translating, .stopped])
  func states(episode: SampleEpisode) async throws {
    for appearance in Snapshot.Appearance.allCases {
      let library = try SampleLibrary()
      try await LibrarySnapshots.shoot(
        "episode-\(episode)", library, at: LibrarySnapshots.reading(library.podcast.id), appearance: appearance,
        episode: episode, standIns: StandIns(moment: MediaMoment(panelFolded: true)), defaults: Self.defaults(.both))
    }
  }

  /// E-S1: the episode goes on playing in the bar under every page.
  @Test(arguments: Snapshot.Appearance.allCases)
  func playBar(appearance: Snapshot.Appearance) async throws {
    let library = try SampleLibrary()
    try await LibrarySnapshots.shoot(
      "play-bar", library, at: WindowState(), appearance: appearance,
      standIns: StandIns(listening: library.podcast.id))
  }

  /// E-S17: in the narrowest window, over an article and on the episode's own page, where the chapters and the
  /// transcript take turns.
  @Test(arguments: Snapshot.Appearance.allCases)
  func narrow(appearance: Snapshot.Appearance) async throws {
    let library = try SampleLibrary()
    try await LibrarySnapshots.shoot(
      "play-bar-narrow", library, at: LibrarySnapshots.reading(library.article.id), appearance: appearance,
      standIns: StandIns(listening: library.podcast.id), size: Size.windowMinimum,
      defaults: LibrarySnapshots.defaults(panel: false))
    try await LibrarySnapshots.shoot(
      "episode-narrow", library, at: LibrarySnapshots.reading(library.podcast.id), appearance: appearance,
      standIns: StandIns(moment: MediaMoment(panelFolded: true)), size: Size.windowMinimum,
      defaults: Self.defaults(.original))
  }

  /// E-S8: a video left while playing goes on in the corner over the main conversation, its subtitles with it.
  @Test(arguments: Snapshot.Appearance.allCases)
  func videoCorner(appearance: Snapshot.Appearance) async throws {
    let library = try SampleLibrary()
    try await LibrarySnapshots.shoot(
      "video-corner", library, at: WindowState(), appearance: appearance,
      standIns: StandIns(listening: library.video.id), defaults: KeyPointSnapshots.defaults())
  }

  static func defaults(_ mode: SubtitleMode) -> UserDefaults {
    let defaults = LibrarySnapshots.defaults(panel: true)
    defaults.set(mode.rawValue, forKey: SubtitleMode.key)
    return defaults
  }
}
