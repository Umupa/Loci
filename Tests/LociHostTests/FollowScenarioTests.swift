import Foundation
import LociMedia
import LociModel
import LociStore
import Testing

@testable import LociHost

/// FO-S1–FO-S7 through the host: following a link, the row and the follow page, new episodes, what is in the
/// library, and stopping.
struct FollowScenarioTests {
  static func reader(_ shows: ScriptedFollows.Show...) -> ScriptedFollows {
    let reader = ScriptedFollows()
    for show in shows { reader.set(show) }
    return reader
  }

  /// FO-S1: the card for a link says who it is; once followed it names that follow, and following again
  /// gives the same one.
  @Test func aFollowedLinkIsKnownAndIsNotFollowedTwice() async throws {
    try await withHost(follows: Self.reader(FollowSamples.dwarkesh)) { host, _, _ in
      let link = URL(string: "https://www.youtube.com/channel/UCdwarkesh/videos")!
      let preview = try await host.run(PreviewFollow(link))
      #expect(preview.name == "Dwarkesh Patel")
      #expect(preview.episodes.count == 3)
      #expect(preview.following == nil)

      let follow = try await host.run(StartFollowing(link))
      #expect(try await host.run(PreviewFollow(link)).following == follow.id)
      #expect(try await host.run(StartFollowing(link)).id == follow.id)
      #expect(place(host).follows().count == 1)
    }
  }

  @Test func aLinkThatCannotBeFollowedIsRefusedSayingWhy() async throws {
    try await withHost(follows: Self.reader()) { host, _, _ in
      await #expect(throws: HostError.self) {
        _ = try await host.run(StartFollowing(URL(string: "https://example.com/post")!))
      }
    }
  }

  /// FO-S3, FO-S4, FO-S6: what is out when following is not new; an hour later the line reads the follow again,
  /// a new video lights the row and leads the page, and opening the page puts the dot out.
  @Test func aNewVideoAnHourLaterIsNewUntilThePageIsOpened() async throws {
    let reader = Self.reader(FollowSamples.dwarkesh)
    try await withHost(follows: reader) { host, _, world in
      let follow = try await host.run(StartFollowing(FollowSamples.channel))
      #expect(try await host.followSummaries().first?.fresh == [])

      reader.change(follow.source) { $0.latest.insert(FollowSamples.video("d", day: 0), at: 0) }
      world.advance(minutes: 30)
      for task in await host.followLine.look() { await task.value }
      #expect(reader.reads(of: follow.source) == 0)

      world.advance(minutes: 31)
      for task in await host.followLine.look() { await task.value }
      #expect(reader.reads(of: follow.source) == 1)
      let summary = try #require(try await host.followSummaries().first)
      #expect(summary.fresh.map(\.title) == ["Video d"])
      #expect(summary.latest?.title == "Video d")
      let page = try #require(try await host.followPage(follow.id))
      #expect(page.entries.map(\.episode.title) == ["Video d", "Video c", "Video b", "Video a"])
      #expect(page.entries.map { $0.isNew(since: page.follow.opened) } == [true, false, false, false])

      _ = try await host.run(SawFollow(follow.id))
      #expect(try await host.followSummaries().first?.fresh == [])
    }
  }

  /// FO-S6: reading the same episodes again changes nothing; a failure is the page's reason until a read works.
  @Test func aFailureIsThePagesReasonUntilAReadWorks() async throws {
    let reader = Self.reader(FollowSamples.zhang)
    try await withHost(follows: reader) { host, _, world in
      let follow = try await host.run(StartFollowing(FollowSamples.show))
      reader.change(follow.source) { $0.failure = FollowFailure(.refused, "denied by IP ACL") }
      world.advance(minutes: 61)
      for task in await host.followLine.look() { await task.value }
      #expect(try await host.followPage(follow.id)?.problem == .refused)
      #expect(try await host.followPage(follow.id)?.entries.count == 2)

      reader.change(follow.source) { $0.failure = nil }
      world.advance(minutes: 61)
      for task in await host.followLine.look() { await task.value }
      #expect(try await host.followPage(follow.id)?.problem == nil)
      #expect(try await host.listItems().isEmpty)
    }
  }

  /// FO-S6: follows are polled at most four at once and at most twelve starts per minute.
  @Test func followLineLimitsConcurrencyAndStartsPerMinute() async throws {
    let reader = ScriptedFollows()
    let total = FollowLine.startsPerMinute + 4
    for index in 1...total {
      var show = FollowSamples.dwarkesh
      show.preview = FollowPreview(
        source: .youtube(channel: "UC\(index)"), name: "Channel \(index)",
        page: URL(string: "https://www.youtube.com/channel/UC\(index)")!, episodes: [])
      reader.set(show)
    }
    try await withHost(follows: reader) { host, _, world in
      for index in 1...total {
        _ = try await host.run(StartFollowing(URL(string: "https://www.youtube.com/channel/UC\(index)")!))
      }
      world.advance(minutes: 61)
      let started = await host.followLine.look()
      #expect(started.count == FollowLine.most)
      for task in started { await task.value }
      for _ in 0..<20 {
        let count = (1...total).reduce(0) { $0 + reader.reads(of: .youtube(channel: "UC\($1)")) }
        if count >= FollowLine.startsPerMinute { break }
        try? await Task.sleep(for: .milliseconds(10))
      }
      let firstMinute = (1...total).reduce(0) { $0 + reader.reads(of: .youtube(channel: "UC\($1)")) }
      #expect(firstMinute == FollowLine.startsPerMinute)

      world.advance(minutes: 1)
      for task in await host.followLine.look() { await task.value }
      for _ in 0..<20 {
        let count = (1...total).reduce(0) { $0 + reader.reads(of: .youtube(channel: "UC\($1)")) }
        if count >= total { break }
        try? await Task.sleep(for: .milliseconds(10))
      }
      let afterNextMinute = (1...total).reduce(0) { $0 + reader.reads(of: .youtube(channel: "UC\($1)")) }
      #expect(afterNextMinute == total)
    }
  }

  /// FO-S4, FO-S5: past episodes are listed when the page opens; the one taken in is known on the page,
  /// and nothing else is taken in.
  @Test func anEpisodeInTheLibraryIsTickedOnThePage() async throws {
    try await withHost(follows: Self.reader(FollowSamples.dwarkesh)) { host, place, _ in
      let follow = try await host.run(StartFollowing(FollowSamples.channel))
      _ = try await host.run(RefreshFollow(follow.id))
      #expect(try await host.followPage(follow.id)?.entries.last?.episode.title == "Video old")
      #expect(try await host.followPage(follow.id)?.entries.contains { $0.isNew(since: follow.opened) } == false)

      let item = try Item(
        id: EntityID(), kind: .video(duration: nil), title: "Video b",
        source: URL(string: "https://youtu.be/b")!)
      try place.store.add(item, content: "")
      let page = await value(host.subscribe(OneFollow(follow.id))) { page in
        page?.entries.contains { $0.item == item.id } == true
      }
      #expect(page??.entries.first { $0.item != nil }?.episode.title == "Video b")
      #expect(try await host.listItems().count == 1)
    }
  }

  /// FO-S7: stopping takes the follow out of the row and keeps what was taken in; undoing brings it back as it was.
  @Test func stoppingCanBeUndone() async throws {
    try await withHost(follows: Self.reader(FollowSamples.zhang)) { host, place, _ in
      let follow = try await host.run(StartFollowing(FollowSamples.show))
      let item = try Item(
        id: EntityID(), kind: .audio(duration: nil), title: "158",
        source: FollowSamples.episode(158, day: -3).link)
      try place.store.add(item, content: "")

      let stopped = try await host.run(StopFollowing(follow.id))
      #expect(try await host.followSummaries().isEmpty)
      #expect(try await host.followPage(follow.id) == nil)
      #expect((try? place.store.item(item.id)) != nil)

      _ = try await host.run(RestoreFollowing(stopped))
      #expect(try await host.followSummaries().map(\.follow) == [follow])
      #expect(try await host.followPage(follow.id)?.entries.count == 2)
    }
  }

  /// FO-S2: an episode names its show, and whether it is followed.
  @Test func anItemsShowCanBeFollowedFromIt() async throws {
    try await withHost(follows: Self.reader(FollowSamples.zhang)) { host, place, _ in
      let item = try Item(
        id: EntityID(), kind: .audio(duration: nil), title: "158", source: FollowSamples.episode(158, day: -3).link)
      try place.store.add(item, content: "")
      _ = await value(host.subscribe(AllItems())) { !$0.isEmpty }

      let before = try #require(try await host.run(FollowOfItem(item.id)))
      #expect(before.following == nil)
      #expect(FollowLink(before.link) == .apple(1_634_356_920))

      let follow = try await host.run(StartFollowing(before.link))
      #expect(try await host.run(FollowOfItem(item.id))?.following == follow.id)
    }
  }

  /// FO-S1, FO-S2, FO-S4: an article RSS feed ticks saved articles ignoring tracking parameters, and an article
  /// with a saved feed URL offers to follow its blog.
  @Test func anArticleFeedTicksSavedArticlesAndCanBeFollowedFromAnArticle() async throws {
    try await withHost(follows: Self.reader(FollowSamples.simon)) { host, place, _ in
      let item = try Item(
        id: EntityID(), kind: .article, title: "Designing Local-First Apps",
        source: URL(string: "https://www.simonwillison.net/2026/Nov/local-first")!)
      try place.store.add(item, content: "# Designing Local-First Apps\n\nBody.")
      _ = try place.store.saveWork(Data(FollowSamples.blogFeed.absoluteString.utf8), named: JobRun.feed, of: item.id)
      _ = await value(host.subscribe(AllItems())) { !$0.isEmpty }

      let offered = try #require(try await host.run(FollowOfItem(item.id)))
      #expect(offered.link == FollowSamples.blogFeed)
      #expect(offered.following == nil)

      let follow = try await host.run(StartFollowing(offered.link))
      #expect(follow.source == .articleFeed(FollowSamples.blogFeed))
      #expect(try await host.run(FollowOfItem(item.id))?.following == follow.id)

      let page = try #require(try await host.followPage(follow.id))
      #expect(page.entries.first?.item == item.id)
      #expect(page.entries.first?.episode.summary == "Files plus SQLite.")
      #expect(page.entries.last?.item == nil)
    }
  }

  /// FO-S8: importing an OPML file follows new feeds, skips already followed ones, and reports failures without
  /// dropping valid feeds.
  @Test func importingOPMLFollowsNewFeedsSkipsExistingAndCountsFailures() async throws {
    let secondURL = URL(string: "https://oxide.computer/atom.xml")!
    let oxide = ScriptedFollows.Show(
      preview: FollowPreview(
        source: .articleFeed(secondURL), name: "Oxide Blog", handle: "oxide.computer",
        page: URL(string: "https://oxide.computer/")!, episodes: []),
      latest: [])
    try await withHost(follows: Self.reader(FollowSamples.simon, oxide)) { host, _, _ in
      _ = try await host.run(StartFollowing(FollowSamples.blogFeed))
      let opml = """
        <opml version="2.0">
          <body>
            <outline text="Simon" xmlUrl="https://simonwillison.net/atom/everything/" />
            <outline text="Oxide" xmlUrl="https://oxide.computer/atom.xml" />
            <outline text="Broken" xmlUrl="https://broken.example.com/feed.xml" />
          </body>
        </opml>
        """
      let report = try await host.run(ImportOPML(opml))
      #expect(report.added.map(\.name) == ["Oxide Blog"])
      #expect(report.existing == 1)
      #expect(report.failed == 1)
      #expect(place(host).follows().count == 2)
    }
  }

  private func place(_ host: LocalHost) -> Store { host.store }
}
