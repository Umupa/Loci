import Foundation
import LociClient
import LociModel
import LociRemote
import LociTestSupport
import Synchronization
import Testing

@Suite(.timeLimit(.minutes(1)))
struct ResumeTests {
  private static let heartbeat = Heartbeat(interval: .seconds(10), dialTimeout: .seconds(5))
  private static let backoff = Backoff(first: .seconds(30), longest: .seconds(120))

  @Test func returningToTheForegroundRetriesImmediatelyAndResetsTheBackoff() async throws {
    try await Client.withFolder { folder in
      let relay = LoopbackRelay()
      let key = try DeviceKey()
      let machine = Machine(id: key.machineID, name: "Mac Studio", model: .studio)
      try folder.saveRoster([PairedPeer(machine: machine, address: key.address, pairedAt: Client.now)])
      let clock = ManualClock()
      let phone = try Client(on: relay, folder: folder, clock: clock, heartbeat: Self.heartbeat, backoff: Self.backoff)
      await phone.paired.start()
      #expect(await until { clock.remainingSleeps.contains(.seconds(30)) })
      clock.advance(by: .seconds(30))
      #expect(await until { clock.remainingSleeps.contains(.seconds(60)) })

      await phone.paired.resume()

      #expect(await until { clock.remainingSleeps == [.seconds(30)] })
      await phone.paired.stop()
    }
  }

  @Test func returningToTheForegroundKeepsAHealthyConnection() async throws {
    try await Self.withPhone { phone, studio, relay, _ in
      await phone.paired.resume()
      await phone.paired.resume()

      let host = phone.paired.open(studio.machine.id)
      await #expect(throws: FakeMac.served) { _ = try await host.run(ListItems()) }
      #expect(await relay.clientDials(to: studio.key.routeToken) == 1)
    }
  }

  @Test func returningToTheForegroundRedialsWhenTheSocketStopsAnswering() async throws {
    try await Self.withPhone { phone, studio, relay, clock in
      await relay.fallSilent()
      let checking = Task { await phone.paired.resume() }
      defer { checking.cancel() }

      try #require(await until { clock.remainingSleeps.filter { $0 == Self.heartbeat.interval }.count == 2 })
      clock.advance(by: Self.heartbeat.interval)

      #expect(await until { await relay.clientDials(to: studio.key.routeToken) == 2 })
      await relay.restart()
    }
  }

  @Test func anOpenSubscriptionReceivesTheValueThatChangedWhileDisconnected() async throws {
    let before = Health(database: .rebuilding, readingStateLost: false, fileProblems: [])
    let after = Health(database: .ready, readingStateLost: false, fileProblems: [])
    let health = Mutex(before)
    let feed: @Sendable (String) -> Data? = { subscription in
      guard subscription == HealthReport.name else { return nil }
      return try? WireCodec.encode(Feed.value(health.withLock { $0 }))
    }
    try await Self.withPhone(feed: feed) { phone, studio, relay, clock in
      let host = phone.paired.open(studio.machine.id)
      var values = host.subscribe(HealthReport()).makeAsyncIterator()
      #expect(await values.next() == .value(before))

      try await Self.disconnect(studio, on: relay, clock: clock)
      health.withLock { $0 = after }
      await relay.registration(of: studio.key.routeToken)
      await phone.paired.resume()

      #expect(await values.next() == .value(after))
      #expect(studio.requests == [HealthReport.name, HealthReport.name])
    }
  }

  @Test func anOpenItemShowsTheUpdatedTextAfterReconnecting() async throws {
    let item = try Item(id: EntityID(), kind: .article, title: "Draft")
    let opening = ItemPage(item: item, text: "First paragraph")
    let finished = ItemPage(item: item, text: "First paragraph\n\nSecond paragraph")
    let page = Mutex(opening)

    let feed: @Sendable (String) -> Data? = { subscription in
      guard subscription == OneItem.name else { return nil }
      return try? WireCodec.encode(Feed.value(page.withLock { $0 }))
    }
    try await Self.withPhone(feed: feed) { phone, studio, relay, clock in
      let host = phone.paired.open(studio.machine.id)
      var values = host.subscribe(OneItem(item: item.id)).makeAsyncIterator()
      #expect(await values.next() == .value(opening))

      try await Self.disconnect(studio, on: relay, clock: clock)
      page.withLock { $0 = finished }
      await relay.registration(of: studio.key.routeToken)
      await phone.paired.resume()

      #expect(await values.next() == .value(finished))
      #expect(studio.requests == [OneItem.name, OneItem.name])
    }
  }

  private static func withPhone(
    feed: @escaping @Sendable (String) -> Data? = { _ in nil },
    _ body: (Client, FakeMac, LoopbackRelay, ManualClock) async throws -> Void
  ) async throws {
    try await Client.withFolder { folder in
      let relay = LoopbackRelay()
      let studio = try await FakeMac("Mac Studio", on: relay, answer: .welcome, feed: feed)
      try folder.saveRoster([studio.peer])
      let clock = ManualClock()
      let phone = try Client(on: relay, folder: folder, clock: clock, heartbeat: heartbeat, backoff: backoff)
      await phone.paired.start()
      do {
        let link = try #require(await phone.paired.link(to: studio.machine.id))
        try #require(await until { await link.currentControl != nil })
        try await body(phone, studio, relay, clock)
      } catch {
        await phone.paired.stop()
        throw error
      }
      await phone.paired.stop()
    }
  }

  private static func disconnect(_ studio: FakeMac, on relay: LoopbackRelay, clock: ManualClock) async throws {
    await relay.restart()
    try #require(await until { clock.remainingSleeps.contains(backoff.first) })
    #expect(await relay.clientDials(to: studio.key.routeToken) == 1)
  }
}
