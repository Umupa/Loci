import Foundation
import LociClient
import LociModel
import LociRemote
import LociStore
import Testing

@testable import LociHost

/// IP-S60 to IP-S67: what a Mac pushes to its phones, sealed for each.
@Suite(.timeLimit(.minutes(1)))
struct PushDeliveryTests {
  static let topic = "com.loci.mobile.dev"

  /// A phone paired with the studio, registered for pushes with `token`, its connection open.
  static func registered(_ macs: TwoMacs, token: Data = Data([1, 2, 3]), activities: [ActivityToken] = []) async throws
    -> (TestPhone, CallerSession)
  {
    let phone = try TestPhone("iPhone", relay: macs.relay)
    try await phone.pair(with: try await macs.studio.service.invite())
    _ = await macs.roster(of: macs.studio) { !$0.phones.isEmpty }
    let (session, _) = try await phone.open(macs.studio)
    let registration = PushRegistration(token: token, environment: .sandbox, topic: topic, activities: activities)
    _ = try await session.call(RegisterPush.name, body: WireCodec.encode(RegisterPush(registration))).get()
    return (phone, session)
  }

  static func opened(_ push: RecordedPush, by phone: TestPhone, from mac: TwoMacs.OneMac) throws -> PushMessage {
    let json = try #require(try JSONSerialization.jsonObject(with: push.envelope.payload) as? [String: Any])
    let sealed = try #require((json["l"] as? String).flatMap { Data(base64Encoded: $0) })
    return try PushKey(phone: phone.key, mac: mac.key.publicKey).open(sealed)
  }

  static func pushes(_ macs: TwoMacs, of kind: PushEnvelope.Kind) async -> [RecordedPush] {
    await macs.relay.pushes.filter { $0.envelope.kind == kind }
  }

  @Test func aPhoneRegistersThroughItsConnectionAndTheMacKeepsIt() async throws {
    try await TwoMacs.with { macs in
      let (phone, session) = try await Self.registered(macs)

      let kept = PairedPhones(root: macs.studio.machineFolder.root).load().first { $0.phone.id == phone.phone.id }
      #expect(kept?.push?.token == Data([1, 2, 3]))
      await session.close()
    }
  }

  @Test func aMacCannotRegisterForPushes() async throws {
    try await TwoMacs.with { macs in
      try await macs.pair()
      let host = macs.laptop.service.open(macs.studio.machine.id)
      let registration = PushRegistration(token: Data([9]), environment: .sandbox, topic: Self.topic)

      await #expect(throws: HostError.self) { _ = try await host.run(RegisterPush(registration)) }
    }
  }

  @Test func aNewCardIsPushedOnceSealedForThePhone() async throws {
    try await TwoMacs.with { macs in
      let (phone, session) = try await Self.registered(macs)

      _ = try await macs.studio.local.run(AddNextUp("E2B 回信想约周四下午聊", asking: "怎么回"))
      #expect(await until { await Self.pushes(macs, of: .alert).count == 1 })

      let push = try #require(await Self.pushes(macs, of: .alert).first)
      let message = try Self.opened(push, by: phone, from: macs.studio)
      #expect(message.body == "E2B 回信想约周四下午聊")
      guard case .card = message.kind else { throw Unexpected() }
      #expect(push.target.token == Data([1, 2, 3]))
      #expect(push.envelope.payload.firstRange(of: Data("E2B".utf8)) == nil)
      try await Task.sleep(for: .milliseconds(200))
      #expect(await Self.pushes(macs, of: .alert).count == 1)
      await session.close()
    }
  }

  @Test func aCardsDeadlineGoesToThePhone() async throws {
    try await TwoMacs.with { macs in
      let (phone, session) = try await Self.registered(macs)
      let deadline = Timestamp(millisecondsSince1970: Timestamp(.now).millisecondsSince1970 + 7_200_000)

      _ = try await macs.studio.local.run(AddNextUp("E2B 回信想约周四下午聊", asking: "怎么回", deadline: deadline))
      #expect(await until { await Self.pushes(macs, of: .alert).count == 1 })

      let message = try Self.opened(
        try #require(await Self.pushes(macs, of: .alert).first), by: phone, from: macs.studio)
      guard case .card(_, _, _, let sent) = message.kind else { throw Unexpected() }
      #expect(sent == deadline)
      await session.close()
    }
  }

  @Test func aCardDeclinedOnTheMacIsTakenBackFromThePhone() async throws {
    try await TwoMacs.with { macs in
      let (phone, session) = try await Self.registered(macs)
      _ = try await macs.studio.local.run(AddNextUp("纳指回撤", asking: "要不要减仓"))
      #expect(await until { await Self.pushes(macs, of: .alert).count == 1 })
      let deck = await firstOf(macs.studio.local.subscribe(WatchNextUps(of: .chat)), within: .seconds(2)) {
        if case .value(let cards) = $0 { !cards.isEmpty } else { false }
      }
      guard case .value(let cards) = deck, let card = cards.first else { throw Unexpected() }

      _ = try await macs.studio.local.run(SetNextUp(card.id, .decline, version: card.version))

      #expect(await until { await Self.pushes(macs, of: .background).count == 1 })
      let withdrawn = try Self.opened(
        try #require(await Self.pushes(macs, of: .background).first), by: phone, from: macs.studio)
      #expect(withdrawn.kind == .withdraw(card.id))
      await session.close()
    }
  }

  @Test func aPhonesQuestionIsAnsweredToThatPhoneOnly() async throws {
    try await TwoMacs.with { macs in
      let (phone, session) = try await Self.registered(macs, activities: [ActivityToken(.reply, token: Data([5]))])

      _ = try await session.call(SendMessage.name, body: WireCodec.encode(SendMessage(to: .main, text: "在吗"))).get()

      #expect(await until { await Self.pushes(macs, of: .alert).count == 1 })
      let reply = try Self.opened(try #require(await Self.pushes(macs, of: .alert).first), by: phone, from: macs.studio)
      #expect(reply.kind == .reply(.main))
      #expect(reply.body == "Hello there.")
      #expect(await until { await Self.pushes(macs, of: .liveActivity).contains { $0.target.token == Data([5]) } })
      let ends = await Self.pushes(macs, of: .liveActivity).filter {
        $0.envelope.payload.firstRange(of: Data("\"end\"".utf8)) != nil
      }
      #expect(ends.count == 1)
      await session.close()
    }
  }

  @Test func aQuestionAskedOnTheMacIsNotPushed() async throws {
    try await TwoMacs.with { macs in
      let (_, session) = try await Self.registered(macs)

      _ = try await macs.studio.local.run(SendMessage(to: .main, text: "在吗"))
      try await Task.sleep(for: .milliseconds(400))

      #expect(await Self.pushes(macs, of: .alert).isEmpty)
      await session.close()
    }
  }

  @Test func aTokenAppleNoLongerKnowsIsForgotten() async throws {
    try await TwoMacs.with { macs in
      let (phone, session) = try await Self.registered(macs, token: Data([4]))
      await macs.relay.forget(token: Data([4]))

      _ = try await macs.studio.local.run(AddNextUp("x", asking: "y"))

      #expect(
        await until {
          PairedPhones(root: macs.studio.machineFolder.root).load().first { $0.phone.id == phone.phone.id }?.push == nil
        })
      await session.close()
    }
  }

  @Test func withoutARelayThatForwardsNothingIsSentAndNothingFails() async throws {
    let place = Place()
    defer { place.remove() }
    let world = TestWorld(agent: FakeAgent())
    let host = try await LocalHost.start(root: place.root, database: place.database, environment: world.environment)
    let phoneKey = try DeviceKey()
    let phone = PairedPhone(
      phone: Phone(id: PhoneID(publicKey: phoneKey.publicKey), name: "iPhone"), publicKey: phoneKey.publicKey,
      pairedAt: Timestamp(millisecondsSince1970: 0),
      push: PushRegistration(token: Data([1]), environment: .sandbox, topic: Self.topic))
    let delivery = PushDelivery(
      host: host, relay: UnsupportedPushRelay(), key: try DeviceKey(), phones: { [phone] }, gone: { _ in },
      ledger: PushLedgerFile(root: place.root), now: { Timestamp(.now) }, newID: { EntityID() },
      clock: ContinuousClock())

    await delivery.take([
      NextUp(
        id: EntityID(), home: .chat, key: "k", kind: .ask(question: "q"), what: "w", shownAt: Timestamp(.now))
    ])

    #expect(PushLedgerFile(root: place.root).load().cards.isEmpty)
  }
}
