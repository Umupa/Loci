import AppKit
import Foundation
import LociModel
import SwiftUI
import Testing

@testable import LociUI

/// The highlights page with its key points, playing only them, an article folded to them, and how subtitles look;
/// in light and dark.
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

  /// K-S2: nothing picked and nothing picking; one quiet line offers to pick.
  @Test(arguments: Snapshot.Appearance.allCases)
  func notPicked(appearance: Snapshot.Appearance) async throws {
    let library = try SampleLibrary()
    try await LibrarySnapshots.shoot(
      "marks-none", library, at: Self.reading(library.video.id), appearance: appearance,
      standIns: StandIns(moment: MediaMoment(panel: .highlights)), keyPoints: .none, defaults: Self.defaults())
  }

  /// M-S12: nothing can pick them; one quiet line sets up the model services, the highlights stay.
  @Test(arguments: Snapshot.Appearance.allCases)
  func notConfigured(appearance: Snapshot.Appearance) async throws {
    let library = try SampleLibrary()
    try await LibrarySnapshots.shoot(
      "marks-unconfigured", library, at: Self.reading(library.video.id), appearance: appearance,
      standIns: StandIns(moment: MediaMoment(panel: .highlights)), keyPoints: .none, defaults: Self.defaults(),
      modelOptions: .none)
  }

  /// K-S2: picking by itself, with the rows shimmering above the highlights.
  @Test(arguments: Snapshot.Appearance.allCases)
  func picking(appearance: Snapshot.Appearance) async throws {
    let library = try SampleLibrary()
    try await LibrarySnapshots.shoot(
      "marks-picking", library, at: Self.reading(library.video.id), appearance: appearance,
      standIns: StandIns(moment: MediaMoment(panel: .highlights)), keyPoints: .picking, defaults: Self.defaults())
  }

  /// K-S3–K-S6, HL-S8: the video's key points among its highlights, the one playing washed in amber.
  @Test(arguments: Snapshot.Appearance.allCases)
  func picked(appearance: Snapshot.Appearance) async throws {
    let library = try SampleLibrary()
    try await LibrarySnapshots.shoot(
      "marks-video", library, at: Self.reading(library.video.id), appearance: appearance,
      standIns: StandIns(moment: MediaMoment(panel: .highlights, onlyKeyPoints: true)), defaults: Self.defaults())
  }

  @Test(arguments: Snapshot.Appearance.allCases)
  func pickedInEnglish(appearance: Snapshot.Appearance) async throws {
    let library = try SampleLibrary()
    try await LibrarySnapshots.shoot(
      "marks-video-en", library, at: Self.reading(library.video.id), appearance: appearance,
      standIns: StandIns(moment: MediaMoment(panel: .highlights)), english: true, defaults: Self.defaults())
  }

  /// K-S1, K-S4, K-S6, HL-S8: an article's key points among its highlights, and the article folded to them.
  @Test(arguments: Snapshot.Appearance.allCases)
  func articleFolded(appearance: Snapshot.Appearance) async throws {
    let library = try SampleLibrary()
    try await LibrarySnapshots.shoot(
      "marks-article", library, at: Self.reading(library.article.id), appearance: appearance,
      standIns: StandIns(moment: MediaMoment(panel: .highlights, onlyKeyPoints: true)), defaults: Self.defaults())
  }

  /// S-S1–S-S3: how subtitles look, open beside the player.
  @Test(arguments: Snapshot.Appearance.allCases)
  func subtitleStyle(appearance: Snapshot.Appearance) async throws {
    let library = try SampleLibrary()
    try await LibrarySnapshots.shoot(
      "subtitle-style", library, at: Self.reading(library.video.id), appearance: appearance,
      standIns: StandIns(moment: MediaMoment(styling: true)), defaults: Self.defaults())
  }

  /// Picking in progress: how far, with pause and cancel, in the line over the shimmering rows.
  @Test(arguments: Snapshot.Appearance.allCases)
  func pickingProgress(appearance: Snapshot.Appearance) async throws {
    let library = try SampleLibrary()
    let page = KeyPointsPage(
      keyPoints: nil, picking: .running(stage: .analyzing, progress: Fraction(0.5), done: 2, total: 4),
      choice: .standard, model: ModelOptions.sample.toolModel)
    try await Self.shootPanel(
      "marks-progress", library: library, item: library.video, page: page, appearance: appearance)
  }

  /// A failed pick says why in one line and offers to pick again; the key points picked before stay.
  @Test(arguments: Snapshot.Appearance.allCases)
  func pickingFailed(appearance: Snapshot.Appearance) async throws {
    let library = try SampleLibrary()
    let page = KeyPointsPage(
      keyPoints: try library.keyPoints(of: library.podcast.id), picking: .failed("The model service timed out."),
      choice: .standard, model: ModelOptions.sample.toolModel)
    try await Self.shootPanel(
      "marks-failed", library: library, item: library.podcast, page: page, appearance: appearance)
  }

  /// A podcast's key points use numbers, not the same cover on every row, among its highlights.
  @Test(arguments: Snapshot.Appearance.allCases)
  func podcastKeyPoints(appearance: Snapshot.Appearance) async throws {
    let library = try SampleLibrary()
    let page = KeyPointsPage(
      keyPoints: try library.keyPoints(of: library.podcast.id), picking: nil, choice: .standard,
      model: ModelOptions.sample.toolModel)
    try await Self.shootPanel(
      "marks-podcast", library: library, item: library.podcast, page: page, playing: 0, appearance: appearance)
  }

  private static func shootPanel(
    _ name: String, library: SampleLibrary, item: Item, page: KeyPointsPage, playing: Int? = nil,
    appearance: Snapshot.Appearance
  ) async throws {
    let notes = try library.notes(on: item.id)
    let points = page.keyPoints?.points ?? []
    let view = MarksPage(
      content: .item(item.id), item: item, whole: nil, keyPoints: page,
      marks: MarkList.timed(
        keyPoints: points, notes: notes.map { PlacedNote(note: $0, range: NSRange(location: 0, length: 1)) }),
      video: nil, progress: { points.firstIndex(of: $0) == playing ? 0.55 : nil },
      openKeyPoint: { _ in }, openNote: { _ in }
    )
    .padding(.top, Spacing.m)
    .background(Palette.canvas)
    .environment(\.covers, Covers())
    .lociHost(FakeHost(try Sample(problems: false), library: library))
    let file = try await Snapshot.render(
      view, named: name, size: CGSize(width: Size.mediaPanel, height: 720), appearance: appearance)
    #expect(try Data(contentsOf: file).count > 10_000)
  }
}
