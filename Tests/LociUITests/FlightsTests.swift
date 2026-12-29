import AppKit
import LociModel
import SwiftUI
import Testing

@testable import LociUI

/// FO-S1, FO-S3: a new follow's picture lands where the follow ends up in the row, even while the row slides in.
@MainActor
struct FlightsTests {
  static let follow = FlightMark.follow(EntityID())

  @Test func aPictureLandsWhereItsPlaceComesToRestNotWhereItStartedSliding() async {
    let flights = Flights()
    var frames = [
      CGRect(x: 0, y: -90, width: 64, height: 64), CGRect(x: 0, y: -40, width: 64, height: 64),
      CGRect(x: 0, y: 120, width: 64, height: 64),
    ]
    flights.mark(Self.follow, at: frames.removeFirst())

    let landing = await flights.resting(Self.follow) {
      if !frames.isEmpty { flights.mark(Self.follow, at: frames.removeFirst()) }
    }

    #expect(landing == CGRect(x: 0, y: 120, width: 64, height: 64))
  }

  @Test func aPlaceThatNeverShowsUpTakesNoPicture() async {
    let flights = Flights()

    let landing = await flights.resting(Self.follow) {}

    #expect(landing == nil)
  }

  @Test func aPlaceThatKeepsMovingTakesThePictureWhereItLastWas() async {
    let flights = Flights()
    var y: CGFloat = 0

    let landing = await flights.resting(Self.follow) {
      y += 1
      flights.mark(Self.follow, at: CGRect(x: 0, y: y, width: 64, height: 64))
    }

    #expect(landing?.minY == y)
  }

  @Test func aFinishedFlightGlowsItsCategoryOnceAndLeavesNoViewBehind() throws {
    let flights = Flights()
    flights.mark(.followCard, at: CGRect(x: 400, y: 200, width: 36, height: 36))

    flights.launch(nil, from: .followCard, to: .category(.audio), rounding: (0.2, 0.2), arc: 120)
    let flight = try #require(flights.flights.first)

    flights.landed(flight)
    #expect(flights.flights.isEmpty)
    #expect(flights.glowing == .audio)

    flights.settled(.audio)
    flights.landed(flight)
    #expect(flights.glowing == nil)
  }

  @Test func aFlightIntoACategoryFadesOutAsItLandsWhileAPlaceWithAPictureStaysOpaque() {
    #expect(FlightMark.category(.audio).fadesOnLanding)
    #expect(!FlightMark.follow(EntityID()).fadesOnLanding)
    #expect(!FlightMark.followHead(EntityID()).fadesOnLanding)
  }
}

/// Taking in an episode flies a compact picture from its mark to the category's sidebar icon and clears the
/// overlay once landed.
@MainActor
@Suite(.serialized, .onStage)
struct EpisodeFlightTests {
  private static func window(_ view: some View, size: CGSize) -> NSWindow {
    let window = NSWindow(
      contentRect: CGRect(origin: CGPoint(x: -20_000, y: -20_000), size: size), styleMask: [.titled],
      backing: .buffered, defer: false)
    window.contentView = NSHostingView(
      rootView: view.frame(width: size.width, height: size.height).environment(\.locale, Locale(identifier: "zh-Hans")))
    window.orderBack(nil)
    return window
  }

  @Test(arguments: [CGSize(width: 228, height: 640), CGSize(width: 228, height: Size.windowMinimum.height)])
  func aCategoryLandsOnItsSidebarIconRatherThanTheWholeRow(size: CGSize) async throws {
    let flights = Flights()
    let window = Self.window(
      Sidebar(place: .constant(.library(.audio)))
        .environment(\.flights, flights),
      size: size)
    defer { window.orderOut(nil) }

    try await eventually("the audio category icon mark to lay out") { flights.frame(of: .category(.audio)) != nil }
    let frame = try #require(flights.frame(of: .category(.audio)))

    #expect(frame.width <= 20)
    #expect(frame.height <= 20)
    #expect(abs(frame.width - frame.height) < 1)
  }

  private static func episodeFrame(in page: FollowPage, for episode: Episode) async throws -> CGRect {
    let flights = Flights()
    let window = Self.window(
      FollowEntries(page: page, seenBefore: page.follow.opened)
        .padding(.horizontal, 40)
        .environment(\.flights, flights),
      size: CGSize(width: 900, height: 400))
    defer { window.orderOut(nil) }

    try await eventually("the episode mark to lay out") { flights.frame(of: .episode(episode.key)) != nil }
    return try #require(flights.frame(of: .episode(episode.key)))
  }

  @Test func aPodcastEpisodeLaunchesFromASquareMarkWhileAVideoLaunchesFromItsThumbnail() async throws {
    let pages = SampleFollows.pages(keeping: EntityID())
    let podcast = try #require(pages.last)
    let podcastEpisode = try #require(podcast.entries.first?.episode)
    let video = try #require(pages.first)
    let videoEpisode = try #require(video.entries.first?.episode)

    let podcastFrame = try await Self.episodeFrame(in: podcast, for: podcastEpisode)
    #expect(podcastFrame.width <= 44)
    #expect(abs(podcastFrame.width - podcastFrame.height) < 1)

    let videoFrame = try await Self.episodeFrame(in: video, for: videoEpisode)
    #expect(videoFrame.width == 176)
    #expect(abs(videoFrame.height - 99) < 1)

    let article = try #require(pages.first { $0.follow.source.kind == .article })
    let articleEntry = try #require(article.entries.first?.episode)
    let articleFrame = try await Self.episodeFrame(in: article, for: articleEntry)
    #expect(articleFrame.width <= 44)
    #expect(abs(articleFrame.width - articleFrame.height) < 1)
  }

  @Test(arguments: [false, true])
  func aFlightClearsItsOverlayAfterLanding(disablesAnimations: Bool) async throws {
    let flights = Flights()
    let key = EpisodeKey(URL(string: "https://www.xiaoyuzhoufm.com/episode/ep159") ?? URL(filePath: "/"))
    let view = HStack {
      Color.clear.frame(width: 17, height: 17).flightMark(.category(.audio))
      Spacer()
      Color.clear.frame(width: 36, height: 36).flightMark(.episode(key))
    }
    .padding(24)
    .overlay { FlightLayer() }
    .transaction { if disablesAnimations { $0.disablesAnimations = true } }
    .environment(\.flights, flights)

    let window = Self.window(view, size: CGSize(width: 600, height: 300))
    defer { window.orderOut(nil) }

    try await eventually("flight marks to lay out") {
      flights.frame(of: .episode(key)) != nil && flights.frame(of: .category(.audio)) != nil
    }
    flights.launch(nil, from: .episode(key), to: .category(.audio), rounding: (0.2, 0.2), arc: 120)

    try await eventually("the flight overlay to clear after landing", within: .seconds(5)) {
      flights.flights.isEmpty && flights.glowing == .audio
    }
  }
}
