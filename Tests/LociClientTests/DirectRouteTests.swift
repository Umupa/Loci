import Foundation
import LociClient
import LociModel
import LociRemote
import Synchronization
import Testing

/// LD-S1–S4, LD-S9: a paired Mac on the same network is reached straight, the relay otherwise, and the way
/// changes with the network without losing what is in progress.
@Suite(.timeLimit(.minutes(1)))
struct DirectRouteTests {
  /// A phone with one paired Mac, both on `lan`; the phone can be taken off it before it starts.
  struct Scene {
    let relay: LoopbackRelay
    let lan: LoopbackLAN
    let studio: FakeMac
    let phone: Client
    let member: LoopbackLAN.Member
    let network: NetworkSwitch

    var host: any LociModel.Host { phone.paired.open(studio.machine.id) }

    func link(_ match: @escaping @Sendable (Link) -> Bool) async -> Link? {
      await firstOf(phone.paired.macs()) { $0.first.map { match($0.link) } ?? false }?.first?.link
    }
  }

  static func with(
    studioDirect: Bool = true, studioSilent: Bool = false, phoneOnLAN: Bool = true, reach: Reach = .automatic,
    callDelay: Duration = .zero,
    feed: @escaping @Sendable (String) -> Data? = { _ in nil },
    _ body: (Scene) async throws -> Void
  ) async throws {
    try await Client.withFolder { folder in
      let relay = LoopbackRelay()
      let lan = LoopbackLAN()
      let studio = try await FakeMac(
        "Mac Studio", on: relay, answer: .welcome, feed: feed, nearby: FakeMac.Nearby(lan: lan, direct: studioDirect),
        callDelay: callDelay)
      if studioSilent { await lan.silence(studio.machine.id) }
      var peer = studio.peer
      peer.reach = reach
      try folder.saveRoster([peer])
      let member = await lan.device()
      if !phoneOnLAN { await lan.leave(member) }
      let network = NetworkSwitch()
      let phone = try Client(
        on: relay, folder: folder,
        heartbeat: Heartbeat(interval: .seconds(10), missesAllowed: 3, dialTimeout: .milliseconds(500)),
        direct: DirectAccess(
          discovery: member, changes: network, patience: .milliseconds(300), probe: .milliseconds(300)))
      await phone.paired.start()
      let scene = Scene(relay: relay, lan: lan, studio: studio, phone: phone, member: member, network: network)
      do {
        try await body(scene)
      } catch {
        await phone.paired.stop()
        throw error
      }
      await phone.paired.stop()
    }
  }

  @Test func aMacOnTheSameNetworkIsOpenedDirectlyAndKeepsWorkingWithoutTheRelay() async throws {
    try await Self.with { scene in
      #expect(await scene.link { $0 == .connected(.direct) } != nil)
      await scene.relay.fallSilent()

      await #expect(throws: FakeMac.served) { _ = try await scene.host.run(ListItems()) }
      #expect(await scene.relay.clientDials(to: scene.studio.key.routeToken) == 0)
    }
  }

  @Test func aDirectDialThatIsNotAnsweredFallsBackToTheRelay() async throws {
    try await Self.with(studioSilent: true) { scene in
      #expect(await scene.link { $0 == .connected(.relay) } != nil)
      #expect(await scene.lan.directDials(to: scene.studio.machine.id) >= 1)
    }
  }

  @Test func onTheRelayTheLinkMovesToDirectWhenTheMacAppearsAndACallInFlightStillAnswers() async throws {
    let ready = Health(database: .ready, readingStateLost: false, fileProblems: [])
    let feed: @Sendable (String) -> Data? = { name in
      name == HealthReport.name ? try? WireCodec.encode(Feed.value(ready)) : nil
    }
    try await Self.with(phoneOnLAN: false, callDelay: .milliseconds(400), feed: feed) { scene in
      #expect(await scene.link { $0 == .connected(.relay) } != nil)
      var reports = scene.host.subscribe(HealthReport()).makeAsyncIterator()
      #expect(await reports.next() == .value(ready))
      let host = scene.host
      let call = Task { () -> HostError? in
        do throws(HostError) {
          _ = try await host.run(ListItems())
          return nil
        } catch {
          return error
        }
      }
      #expect(await until { scene.studio.requests.contains(ListItems.name) })

      await scene.lan.join(scene.member)

      #expect(await scene.link { $0 == .connected(.direct) } != nil)
      #expect(await call.value == FakeMac.served)
      #expect(await reports.next() == .value(ready))
      #expect(scene.studio.requests.filter { $0 == HealthReport.name }.count == 2)
    }
  }

  @Test func leavingTheNetworkMovesToTheRelayAsSoonAsTheNetworkChanges() async throws {
    try await Self.with { scene in
      #expect(await scene.link { $0 == .connected(.direct) } != nil)

      await scene.lan.leave(scene.member)
      await scene.network.change()

      #expect(await scene.link { $0 == .connected(.relay) } != nil)
      await #expect(throws: FakeMac.served) { _ = try await scene.host.run(ListItems()) }
    }
  }

  @Test func localOnlyNeverDialsTheRelayAndIsAwayOffTheNetwork() async throws {
    try await Self.with(phoneOnLAN: false, reach: .localOnly) { scene in
      #expect(await scene.link { $0 == .away } != nil)
      await #expect(throws: HostError.offline) { _ = try await scene.host.run(ListItems()) }

      await scene.lan.join(scene.member)

      #expect(await scene.link { $0 == .connected(.direct) } != nil)
      #expect(await scene.relay.clientDials(to: scene.studio.key.routeToken) == 0)
    }
  }

  @Test func choosingLocalOnlyLeavesTheRelayAndIsKeptInTheRoster() async throws {
    try await Self.with(phoneOnLAN: false) { scene in
      #expect(await scene.link { $0 == .connected(.relay) } != nil)

      await scene.phone.paired.setReach(.localOnly, for: scene.studio.machine.id)

      let mac = await firstOf(scene.phone.paired.macs()) { $0.first?.link == .away }?.first
      #expect(mac?.reach == .localOnly)
      #expect(scene.phone.folder.roster().first?.reach == .localOnly)

      await scene.phone.paired.setReach(.automatic, for: scene.studio.machine.id)
      #expect(await scene.link { $0 == .connected(.relay) } != nil)
    }
  }

  @Test func aMacWithoutDirectConnectionsIsOpenedThroughTheRelay() async throws {
    try await Self.with(studioDirect: false) { scene in
      #expect(await scene.link { $0 == .connected(.relay) } != nil)
      #expect(await scene.lan.directDials(to: scene.studio.machine.id) == 0)
    }
  }

  @Test func aMacWithoutDirectConnectionsIsAwayWhenLocalOnly() async throws {
    try await Self.with(studioDirect: false, reach: .localOnly) { scene in
      #expect(await scene.link { $0 == .away } != nil)
      #expect(await scene.relay.clientDials(to: scene.studio.key.routeToken) == 0)
    }
  }
}

/// The first element of a stream that matches, or `nil` after `timeout`.
func firstOf<Element: Sendable>(
  _ stream: AsyncStream<Element>, within timeout: Duration = .seconds(5),
  where match: @escaping @Sendable (Element) -> Bool
) async -> Element? {
  await withTaskGroup(of: Element?.self) { group in
    group.addTask {
      for await element in stream where match(element) { return element }
      return nil
    }
    group.addTask {
      try? await Task.sleep(for: timeout)
      return nil
    }
    let found = await group.next() ?? nil
    group.cancelAll()
    return found
  }
}
