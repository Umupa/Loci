import Foundation
import LociClient
import LociModel
import LociRemote
import LociTestSupport
import Testing

/// LD-S6 on the phone's side, and what a phone sees of Macs nearby and of a Mac that answers badly.
@Suite(.timeLimit(.minutes(1)))
struct DirectPairingTests {
  static func phone(
    on relay: LoopbackRelay, lan: LoopbackLAN, folder: MachineFolder,
    heartbeat: Heartbeat = Heartbeat(interval: .milliseconds(50), missesAllowed: 3, dialTimeout: .milliseconds(300))
  ) async throws -> Client {
    try Client(
      on: relay, folder: folder, heartbeat: heartbeat,
      direct: DirectAccess(discovery: await lan.device(), changes: UnchangingNetwork(), patience: .milliseconds(300)))
  }

  @Test func nearbyListsOnlyTheMacsNotYetPaired() async throws {
    try await Client.withFolder { folder in
      let relay = LoopbackRelay()
      let lan = LoopbackLAN()
      let studio = try await FakeMac("Mac Studio", on: relay, answer: .welcome, nearby: FakeMac.Nearby(lan: lan))
      let mini = try await FakeMac("Mac mini", on: relay, answer: .welcome, nearby: FakeMac.Nearby(lan: lan))
      try folder.saveRoster([studio.peer])
      let phone = try await Self.phone(on: relay, lan: lan, folder: folder)
      await phone.paired.start()

      let found = await firstOf(phone.paired.nearby()) { !$0.isEmpty }
      #expect(found?.map(\.id) == [mini.machine.id])
      await phone.paired.stop()
    }
  }

  @Test func aPhonePairsWithANearbyMacByCodeOverADirectConnection() async throws {
    try await Client.withFolder { folder in
      let relay = LoopbackRelay()
      let lan = LoopbackLAN()
      let studio = try await FakeMac("Mac Studio", on: relay, answer: .welcome, nearby: FakeMac.Nearby(lan: lan))
      let phone = try await Self.phone(on: relay, lan: lan, folder: folder)
      await phone.paired.start()
      let mac = try #require(await firstOf(phone.paired.nearby()) { !$0.isEmpty }?.first)

      var steps = phone.paired.pair(with: mac).makeAsyncIterator()

      guard case .code = await steps.next() else {
        Issue.record("no code shown")
        return
      }
      #expect(await steps.next() == .paired(studio.machine))
      #expect(await steps.next() == nil)
      #expect(phone.folder.roster().map(\.machine) == [studio.machine])
      #expect(studio.callers.first?.id == .phone(phone.me.id))
      #expect(await lan.directDials(to: studio.machine.id) >= 1)
      await phone.paired.stop()
    }
  }

  @Test func aPhoneCannotPairByCodeWithAMacFromBeforeDirectConnections() async throws {
    try await Client.withFolder { folder in
      let relay = LoopbackRelay()
      let lan = LoopbackLAN()
      let studio = try await FakeMac(
        "Mac Studio", on: relay, answer: .welcome, nearby: FakeMac.Nearby(lan: lan, direct: false))
      let phone = try await Self.phone(on: relay, lan: lan, folder: folder)
      await phone.paired.start()
      let mac = try #require(await firstOf(phone.paired.nearby()) { !$0.isEmpty }?.first)
      #expect(mac.id == studio.machine.id)

      var steps = phone.paired.pair(with: mac).makeAsyncIterator()

      #expect(await steps.next() == .failed(.olderMac))
      #expect(phone.folder.roster().isEmpty)
      await phone.paired.stop()
    }
  }

  @Test func aValueTheMacSendsThatCannotBeReadEndsTheWaitWithUnavailable() async throws {
    try await Client.withFolder { folder in
      let relay = LoopbackRelay()
      let studio = try await FakeMac("Mac Studio", on: relay, answer: .welcome) { name in
        name == HealthReport.name ? Data(#"{"nothing":"readable"}"#.utf8) : nil
      }
      try folder.saveRoster([studio.peer])
      let phone = try Client(on: relay, folder: folder)
      await phone.paired.start()

      let reports = phone.paired.open(studio.machine.id).subscribe(HealthReport())

      let first = await firstOf(reports) { $0 != .unavailable(.offline) }
      #expect(first == .unavailable(.storage("cannot read \(HealthReport.name) from the Mac")))
      await phone.paired.stop()
    }
  }

  @Test func aDataConnectionThatIsNeverAnsweredGivesUpAfterTheDialTimeout() async throws {
    try await Client.withFolder { folder in
      let relay = LoopbackRelay()
      let studio = try await FakeMac("Mac Studio", on: relay, answer: .welcome, holdsData: true)
      try folder.saveRoster([studio.peer])
      let clock = ManualClock()
      let heartbeat = Heartbeat(interval: .seconds(3600), dialTimeout: .seconds(5))
      let phone = try Client(on: relay, folder: folder, clock: clock, heartbeat: heartbeat)
      await phone.paired.start()
      let host = phone.paired.open(studio.machine.id)
      await #expect(throws: FakeMac.served) { _ = try await host.run(ListItems()) }

      let reading = Task { () -> HostError? in
        do throws(HostError) {
          _ = try await host.run(ReadCover(item: EntityID()))
          return nil
        } catch {
          return error
        }
      }
      try #require(await until { studio.callers.count == 2 && clock.remainingSleeps.contains(heartbeat.dialTimeout) })
      clock.advance(by: heartbeat.dialTimeout)

      #expect(await reading.value == .offline)
      await phone.paired.stop()
    }
  }
}
