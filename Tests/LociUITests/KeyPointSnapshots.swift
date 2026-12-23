import AppKit
import Foundation
import LociModel
import SwiftUI
import Testing

@testable import LociUI

/// The key points page, playing only them, an article folded to them, and how subtitles look; in light and
/// dark.
@MainActor
@Suite(.serialized, .onStage)
struct KeyPointSnapshots {
  static func reading(_ item: EntityID) -> WindowState {
    LibrarySnapshots.reading(item)
  }

  /// Subtitles over the picture.
  static func defaults() -> UserDefaults {
    let defaults = LibrarySnapshots.defaults(panel: true)
    defaults.set(true, forKey: "subtitlesShown")
    defaults.set(SubtitleMode.both.rawValue, forKey: SubtitleMode.key)
    return defaults
  }

  /// K-S2: nothing picked yet; the page offers to pick.
  @Test(arguments: Snapshot.Appearance.allCases)
  func notPicked(appearance: Snapshot.Appearance) async throws {
    let library = try SampleLibrary()
    try await LibrarySnapshots.shoot(
      "keypoints-none", library, at: Self.reading(library.video.id), appearance: appearance,
      standIns: StandIns(moment: MediaMoment(panel: .keyPoints)), keyPoints: .none, defaults: Self.defaults())
  }

  /// M-S12: nothing can pick them; the page offers to configure the model services.
  @Test(arguments: Snapshot.Appearance.allCases)
  func notConfigured(appearance: Snapshot.Appearance) async throws {
    let library = try SampleLibrary()
    try await LibrarySnapshots.shoot(
      "keypoints-unconfigured", library, at: Self.reading(library.video.id), appearance: appearance,
      standIns: StandIns(moment: MediaMoment(panel: .keyPoints)), keyPoints: .none, defaults: Self.defaults(),
      modelOptions: .none)
  }

  /// K-S2: picking, with the rows shimmering where they will be.
  @Test(arguments: Snapshot.Appearance.allCases)
  func picking(appearance: Snapshot.Appearance) async throws {
    let library = try SampleLibrary()
    try await LibrarySnapshots.shoot(
      "keypoints-picking", library, at: Self.reading(library.video.id), appearance: appearance,
      standIns: StandIns(moment: MediaMoment(panel: .keyPoints)), keyPoints: .picking, defaults: Self.defaults())
  }

  /// K-S3–K-S6: the key points of the video with the one playing washed in amber, only the key points playing.
  @Test(arguments: Snapshot.Appearance.allCases)
  func picked(appearance: Snapshot.Appearance) async throws {
    let library = try SampleLibrary()
    try await LibrarySnapshots.shoot(
      "keypoints-video", library, at: Self.reading(library.video.id), appearance: appearance,
      standIns: StandIns(moment: MediaMoment(panel: .keyPoints, onlyKeyPoints: true)), defaults: Self.defaults())
  }

  @Test(arguments: Snapshot.Appearance.allCases)
  func pickedInEnglish(appearance: Snapshot.Appearance) async throws {
    let library = try SampleLibrary()
    try await LibrarySnapshots.shoot(
      "keypoints-video-en", library, at: Self.reading(library.video.id), appearance: appearance,
      standIns: StandIns(moment: MediaMoment(panel: .keyPoints)), english: true, defaults: Self.defaults())
  }

  /// K-S1, K-S4, K-S6: an article's key points beside it, and the article folded to them.
  @Test(arguments: Snapshot.Appearance.allCases)
  func articleFolded(appearance: Snapshot.Appearance) async throws {
    let library = try SampleLibrary()
    try await LibrarySnapshots.shoot(
      "keypoints-article", library, at: Self.reading(library.article.id), appearance: appearance,
      standIns: StandIns(moment: MediaMoment(panel: .keyPoints, onlyKeyPoints: true)), defaults: Self.defaults())
  }

  /// S-S1–S-S3: how subtitles look, open beside the player.
  @Test(arguments: Snapshot.Appearance.allCases)
  func subtitleStyle(appearance: Snapshot.Appearance) async throws {
    let library = try SampleLibrary()
    try await LibrarySnapshots.shoot(
      "subtitle-style", library, at: Self.reading(library.video.id), appearance: appearance,
      standIns: StandIns(moment: MediaMoment(styling: true)), defaults: Self.defaults())
  }

  /// Picking in progress with live chunk count, percent, progress bar and pause/cancel controls.
  @Test(arguments: Snapshot.Appearance.allCases)
  func pickingProgress(appearance: Snapshot.Appearance) async throws {
    let library = try SampleLibrary()
    let page = KeyPointsPage(
      keyPoints: nil,
      picking: .running(stage: .analyzing, progress: Fraction(0.5), done: 2, total: 4),
      choice: .standard,
      model: ModelOptions.sample.toolModel)
    try await Self.shootPanel(
      "keypoints-progress", library: library, item: library.video, page: page, appearance: appearance)
  }

  /// Paused picking keeps previously picked key points visible below the one-click resume card.
  @Test(arguments: Snapshot.Appearance.allCases)
  func pickingPaused(appearance: Snapshot.Appearance) async throws {
    let library = try SampleLibrary()
    let page = KeyPointsPage(
      keyPoints: try library.keyPoints(of: library.video.id),
      picking: .paused(stage: .analyzing, progress: Fraction(0.5), done: 2, total: 4),
      choice: .standard,
      model: ModelOptions.sample.toolModel)
    try await Self.shootPanel(
      "keypoints-paused", library: library, item: library.video, page: page,
      current: (index: 1, progress: 0.4), appearance: appearance)
  }

  /// Podcast key points use numbered rows without repeating the same square cover on every row.
  @Test(arguments: Snapshot.Appearance.allCases)
  func podcastKeyPoints(appearance: Snapshot.Appearance) async throws {
    let library = try SampleLibrary()
    let page = KeyPointsPage(
      keyPoints: try library.keyPoints(of: library.podcast.id),
      picking: nil,
      choice: .standard,
      model: ModelOptions.sample.toolModel)
    try await Self.shootPanel(
      "keypoints-podcast", library: library, item: library.podcast, page: page,
      current: (index: 0, progress: 0.55), appearance: appearance)
  }

  private static func shootPanel(
    _ name: String, library: SampleLibrary, item: Item, page: KeyPointsPage,
    current: (index: Int, progress: Double?)? = nil, appearance: Snapshot.Appearance
  ) async throws {
    let view = KeyPointsPanel(item: item.id, media: item, page: page, current: current, frames: nil, open: { _ in })
      .padding(.top, Spacing.m)
      .background(Palette.well)
      .environment(\.covers, Covers())
      .lociHost(FakeHost(try Sample(problems: false), library: library))
    let file = try await Snapshot.render(
      view, named: name, size: CGSize(width: Size.mediaPanel, height: 640), appearance: appearance)
    #expect(try Data(contentsOf: file).count > 10_000)
  }
}
