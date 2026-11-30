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
    let name = Mutex("Loci")
    let feed: @Sendable (String) -> Data? = { subscription in
      guard subscription == CompanionName.name else { return nil }
      return try? WireCodec.encode(Feed.value(name.withLock { $0 }))
    }
    try await Self.withPhone(feed: feed) { phone, studio, relay, clock in
      let host = phone.paired.open(studio.machine.id)
      var values = host.subscribe(CompanionName()).makeAsyncIterator()
      #expect(await values.next() == .value("Loci"))

      try await Self.disconnect(studio, on: relay, clock: clock)
      name.withLock { $0 = "小满" }
      await relay.registration(of: studio.key.routeToken)
      await phone.paired.resume()

      #expect(await values.next() == .value("小满"))
      #expect(studio.requests == [CompanionName.name, CompanionName.name])
    }
  }

  @Test func anOpenConversationShowsTheCompleteReplyAfterReconnectingMidTurn() async throws {
    let prompt = Message(id: EntityID(), at: Client.now, body: .prompt(Prompt(text: "Hi", purpose: .chat)))
    let replyID = EntityID()
    let opening = Message(id: replyID, at: Client.now, body: .reply("Hello"))
    let reply = Message(id: replyID, at: Client.now, body: .reply("Hello, how can I help?"))
    let streaming = Conversation(
      ref: .main, entries: [], turn: LiveTurn(startedAt: Client.now, messages: [prompt, opening]))
    let finished = Conversation(ref: .main, entries: [.message(prompt), .message(reply)], turn: nil)
    let conversation = Mutex(streaming)

    let feed: @Sendable (String) -> Data? = { subscription in
      guard subscription == OneConversation.name else { return nil }
      return try? WireCodec.encode(Feed.value(conversation.withLock { $0 }))
    }
    try await Self.withPhone(feed: feed) { phone, studio, relay, clock in
      let host = phone.paired.open(studio.machine.id)
      var values = host.subscribe(OneConversation(.main)).makeAsyncIterator()
      #expect(await values.next() == .value(streaming))

      try await Self.disconnect(studio, on: relay, clock: clock)
      conversation.withLock { $0 = finished }
      await relay.registration(of: studio.key.routeToken)
      await phone.paired.resume()

      #expect(await values.next() == .value(finished))
      #expect(studio.requests == [OneConversation.name, OneConversation.name])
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
