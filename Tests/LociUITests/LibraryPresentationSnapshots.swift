import AppKit
import LociModel
import SwiftUI
import Testing

@testable import LociUI

@MainActor
@Suite(.serialized, .onStage)
struct LibraryPresentationSnapshots {
  @Test(arguments: Snapshot.Appearance.allCases)
  func mixedGallery(appearance: Snapshot.Appearance) async throws {
    let activity = Activity()
    let quiet = Quiet(activity)
    try await LibrarySnapshots.shoot(
      "library-gallery-mixed", try Self.library(), at: WindowState(place: .library(nil)), appearance: appearance,
      standIns: StandIns(), activity: activity, until: { _ in quiet.settled() })
  }

  @Test(arguments: Snapshot.Appearance.allCases)
  func savedListPreference(appearance: Snapshot.Appearance) async throws {
    let defaults = LibrarySnapshots.defaults(panel: true)
    defaults.set(LibraryPresentation.list.rawValue, forKey: LibraryPresentation.key)
    let activity = Activity()
    let quiet = Quiet(activity)
    try await LibrarySnapshots.shoot(
      "library-list", try Self.library(), at: WindowState(place: .library(nil)), appearance: appearance,
      standIns: StandIns(), defaults: defaults, activity: activity, until: { _ in quiet.settled() })
  }

  @Test(arguments: Snapshot.Appearance.allCases)
  func listShowsRunningPausedAndFailedJobs(appearance: Snapshot.Appearance) async throws {
    let defaults = LibrarySnapshots.defaults(panel: true)
    defaults.set(LibraryPresentation.list.rawValue, forKey: LibraryPresentation.key)
    try await LibrarySnapshots.shoot(
      "library-list-work", try SampleLibrary().withGalleryWork(), at: WindowState(place: .library(nil)),
      appearance: appearance, standIns: StandIns(), defaults: defaults)
  }

  @Test(arguments: Snapshot.Appearance.allCases, [false, true])
  func papersKeepTheirTypeInTheArticlesList(appearance: Snapshot.Appearance, english: Bool) async throws {
    let defaults = LibrarySnapshots.defaults(panel: true)
    defaults.set(LibraryPresentation.list.rawValue, forKey: LibraryPresentation.key)
    let name = english ? "library-articles-list-en" : "library-articles-list"
    try await LibrarySnapshots.shoot(
      name, try Self.library(), at: WindowState(place: .library(.article)), appearance: appearance,
      english: english, defaults: defaults)
  }

  @Test(arguments: Snapshot.Appearance.allCases)
  func collapsedSidebarKeepsTheBarClearOfTheWindowsButtons(appearance: Snapshot.Appearance) async throws {
    let defaults = LibrarySnapshots.defaults(panel: true)
    defaults.set(false, forKey: "sidebarShown")
    try await LibrarySnapshots.shoot(
      "library-sidebar-collapsed", try Self.library(), at: WindowState(place: .library(nil)), appearance: appearance,
      standIns: StandIns(), size: CGSize(width: 900, height: 640), defaults: defaults)
  }

  /// A-S2: a link typed into the field, which takes it in on Return.
  @Test(arguments: Snapshot.Appearance.allCases)
  func fieldHoldingALink(appearance: Snapshot.Appearance) async throws {
    try await LibrarySnapshots.shoot(
      "library-field-link", try Self.library(), at: WindowState(place: .library(nil)), appearance: appearance,
      standIns: StandIns(typed: "https://blog.cloudflare.com/pingora-open-source/"))
  }

  /// A-S12: words typed into the field search the library as they are typed.
  @Test(arguments: Snapshot.Appearance.allCases)
  func fieldSearching(appearance: Snapshot.Appearance) async throws {
    try await LibrarySnapshots.shoot(
      "library-field-search", try Self.library(), at: WindowState(place: .library(nil)), appearance: appearance,
      standIns: StandIns(typed: "the"))
  }

  /// A-S1: a narrow window keeps the field, narrower and slid clear of the title.
  @Test(arguments: Snapshot.Appearance.allCases)
  func narrowBar(appearance: Snapshot.Appearance) async throws {
    try await LibrarySnapshots.shoot(
      "library-bar-narrow", try Self.library(), at: WindowState(place: .library(.article)), appearance: appearance,
      standIns: StandIns(), size: CGSize(width: Size.windowMinimum.width, height: 560))
  }

  /// A-S13: only part of the library is shown, and the view menu's button carries a dot.
  @Test(arguments: Snapshot.Appearance.allCases)
  func filteredByReading(appearance: Snapshot.Appearance) async throws {
    try await LibrarySnapshots.shoot(
      "library-filtered", try Self.library(), at: WindowState(place: .library(nil)), appearance: appearance,
      standIns: StandIns(libraryFilter: .reading))
  }

  @Test(arguments: Snapshot.Appearance.allCases)
  func narrowTaskDockShowsJobsAndKeyPointPicking(appearance: Snapshot.Appearance) async throws {
    let library = try SampleLibrary().withGalleryWork()
    let items = Dictionary(library.items.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    let actions = CardActions(pause: { _ in }, resume: { _ in }, cancel: { _ in }, fix: { _, _ in })
    let kpActions = KeyPointDockActions(pause: { _ in }, resume: { _ in }, cancel: { _ in })
    let jobs = [library.jobs[0], library.jobs[2]]
    let picking: [EntityID: KeyPointPicking] = [
      library.article.id: .running(stage: .analyzing, progress: Fraction(0.6), done: 3, total: 5),
      library.podcast.id: .paused(stage: .analyzing, progress: Fraction(0.4), done: 2, total: 5),
    ]
    let view = ZStack(alignment: .bottom) {
      Palette.canvas
      TaskDock(
        jobs: jobs, items: items, actions: actions, picking: picking, keyPointActions: kpActions
      )
      .padding(.bottom, 20)
    }
    .environment(\.covers, Covers())
    .environment(\.standIns, StandIns(pointedCard: library.article.id, taskDockOpen: true))
    .lociHost(FakeHost(try Sample(problems: false), library: library))
    let file = try await Snapshot.render(
      view, named: "task-dock-narrow", size: CGSize(width: 480, height: 480), appearance: appearance,
      settle: .milliseconds(600))
    #expect(try Data(contentsOf: file).count > 10_000)
  }

  @Test(arguments: Snapshot.Appearance.allCases)
  func bulkSelectionBarFloatsOverSelectedCards(appearance: Snapshot.Appearance) async throws {
    let library = try SampleLibrary()
    let cards = Array(library.items.prefix(6))
    let actions = ItemActions(rename: { _ in }, changeCover: { _ in }, delete: { _ in })
    let card = CardActions(pause: { _ in }, resume: { _ in }, cancel: { _ in }, fix: { _, _ in })
    let view = ZStack(alignment: .bottom) {
      ScrollView {
        LibraryEntries(
          items: cards, jobs: [:], progress: Progress(states: library.states),
          chosen: [cards[0].id, cards[1].id, cards[2].id], renaming: nil,
          click: { _ in }, actions: card, menu: { ItemMenu(item: $0, acted: [$0.id], actions: actions) },
          renamed: { _, _ in }
        )
        .padding(28)
      }
      BulkActionBar(count: 3, delete: {}, clear: {}).padding(.bottom, 20)
    }
    .background(Palette.canvas)
    .environment(\.covers, Covers())
    .environment(\.standIns, StandIns())
    .lociHost(FakeHost(try Sample(problems: false), library: library))
    let file = try await Snapshot.render(
      view, named: "library-bulk-bar", size: CGSize(width: 900, height: 600), appearance: appearance,
      settle: .milliseconds(800))
    #expect(try Data(contentsOf: file).count > 10_000)
  }

  private static func library() throws -> SampleLibrary {
    var library = try SampleLibrary()
    let paper = try Item(
      id: library.attention.id, kind: .paper, title: library.attention.title,
      source: library.attention.source, site: library.attention.site)
    library.items = library.items.map { $0.id == paper.id ? paper : $0 }
    let readAt = Timestamp(millisecondsSince1970: 1_763_337_610_000)
    library.states[paper.id] = ReadingState(
      position: .item(paper.id, .page(try PageRegion(page: 6))), finished: false, updatedAt: readAt)
    library.states[library.article.id] = ReadingState(
      position: .item(library.article.id, .quote(try TextQuote("How Pingora Works"))), finished: false,
      updatedAt: readAt)
    for id in try [paper.id, library.uring, library.named("大模型"), library.named("The Log")] {
      library.covers[id] = nil
    }
    library.jobs = []
    return library
  }
}
