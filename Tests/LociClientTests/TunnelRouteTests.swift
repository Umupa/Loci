import Foundation
import LociClient
import LociModel
import LociRemote
import Testing

/// LD-S10–S14: a paired Mac that is not on the same network but shares a tunnel with the phone is reached straight
/// at the addresses it gave, before and instead of the relay.
@Suite(.timeLimit(.minutes(1)))
struct TunnelRouteTests {
  struct Scene {
    let relay: LoopbackRelay
    let lan: LoopbackLAN
    let studio: FakeMac
    let phone: Client
    let member: LoopbackLAN.Member
    let network: NetworkSwitch
    let studioMember: LoopbackLAN.Member

    var host: any LociModel.Host { phone.paired.open(studio.machine.id) }

    func link(_ match: @escaping @Sendable (Link) -> Bool) async -> Link? {
      await firstOf(phone.paired.macs()) { $0.first.map { match($0.link) } ?? false }?.first?.link
    }

    var relayDials: Int {
      get async { await relay.clientDials(to: studio.key.routeToken) }
    }

    func tunnelAddress() async -> DirectAddress? {
      await lan.address(of: studioMember, .tunnel)
    }
  }

  /// The phone off the studio's network; `tunnel` puts them on one tunnel. `remembered` is what the roster holds of
  /// the studio's addresses before the phone starts, made from the studio's real tunnel address.
  static let itsOwn: @Sendable (DirectAddress) -> [DirectAddress] = { [$0] }

  static func with(
    tunnel: Bool = true, reach: Reach = .automatic, givesAddresses: Bool = true,
    capabilities: WireCapabilities? = Wire.capabilities,
    remembered: @escaping @Sendable (DirectAddress) -> [DirectAddress] = { _ in [] },
    _ body: (Scene) async throws -> Void
  ) async throws {
    try await Client.withFolder { folder in
      let relay = LoopbackRelay()
      let lan = LoopbackLAN()
      let studio = try await FakeMac(
        "Mac Studio", on: relay, answer: .welcome, capabilities: capabilities,
        nearby: FakeMac.Nearby(lan: lan, givesAddresses: givesAddresses))
      let studioMember = try #require(studio.member)
      try #require(await until { await lan.address(of: studioMember, .tunnel) != nil })
      let real = try #require(await lan.address(of: studioMember, .tunnel))
      var peer = studio.peer
      peer.reach = reach
      peer.addresses = remembered(real)
      try folder.saveRoster([peer])
      let member = await lan.device()
      await lan.leave(member)
      if tunnel { await lan.tunnel(member, studioMember) }
      let network = NetworkSwitch()
      let phone = try Client(
        on: relay, folder: folder,
        heartbeat: Heartbeat(interval: .seconds(10), missesAllowed: 3, dialTimeout: .milliseconds(500)),
        direct: DirectAccess(
          discovery: member, changes: network, patience: .milliseconds(300), probe: .milliseconds(300)))
      await phone.paired.start()
      let scene = Scene(
        relay: relay, lan: lan, studio: studio, phone: phone, member: member, network: network,
        studioMember: studioMember)
      do {
        try await body(scene)
      } catch {
        await phone.paired.stop()
        throw error
      }
      await phone.paired.stop()
    }
  }

  @Test func aMacOnTheRelayMovesToItsTunnelOnceItGivesItsAddresses() async throws {
    try await Self.with { scene in
      #expect(await scene.link { $0 == .connected(.tunnel) } != nil)
      #expect(await scene.relayDials >= 1)
      let tunnel = await scene.tunnelAddress()
      #expect(await until { scene.phone.folder.roster().first?.addresses.contains { $0 == tunnel } == true })
      await #expect(throws: FakeMac.served) { _ = try await scene.host.run(ListItems()) }
    }
  }

  @Test func rememberedAddressesOpenTheMacWithoutTheRelay() async throws {
    try await Self.with(remembered: Self.itsOwn) { scene in
      #expect(await scene.link { $0 == .connected(.tunnel) } != nil)
      await scene.relay.fallSilent()

      await #expect(throws: FakeMac.served) { _ = try await scene.host.run(ListItems()) }
      #expect(await scene.relayDials == 0)
    }
  }

  @Test func aRememberedAddressThatNoLongerAnswersFallsBackToTheRelayAndMovesToTheNewOne() async throws {
    let stale: @Sendable (DirectAddress) -> [DirectAddress] = {
      [DirectAddress(host: $0.host, port: $0.port + 1, kind: .tunnel)]
    }
    try await Self.with(remembered: stale) { scene in
      #expect(await scene.link { $0 == .connected(.tunnel) } != nil)
      #expect(await scene.relayDials >= 1)
      let tunnel = await scene.tunnelAddress()
      #expect(await until { scene.phone.folder.roster().first?.addresses.contains { $0 == tunnel } == true })
    }
  }

  @Test func aMacThatGivesNoAddressesStaysOnTheRelay() async throws {
    let older = WireCapabilities(
      protocolVersion: Wire.protocolVersion, commands: Wire.capabilities.commands,
      subscriptions: Wire.capabilities.subscriptions.subtracting([DirectAddress.feed]))
    try await Self.with(givesAddresses: false, capabilities: older) { scene in
      #expect(await scene.link { $0 == .connected(.relay) } != nil)
      await #expect(throws: FakeMac.served) { _ = try await scene.host.run(ListItems()) }

      #expect(await scene.link { $0 == .connected(.relay) } != nil)
      #expect(!scene.studio.wasAskedForAddresses)
      #expect(scene.phone.folder.roster().first?.addresses == [])
    }
  }

  @Test func directOnlyReachesTheMacThroughItsTunnelAndNeverDialsTheRelay() async throws {
    try await Self.with(reach: .localOnly, remembered: Self.itsOwn) { scene in
      #expect(await scene.link { $0 == .connected(.tunnel) } != nil)
      #expect(await scene.relayDials == 0)
    }
  }

  @Test func directOnlyIsAwayWhileTheTunnelIsDownAndConnectsOnceItIsUp() async throws {
    try await Self.with(tunnel: false, reach: .localOnly, remembered: Self.itsOwn) { scene in
      #expect(await scene.link { $0 == .away } != nil)

      await scene.lan.tunnel(scene.member, scene.studioMember)
      await scene.network.change()

      #expect(await scene.link { $0 == .connected(.tunnel) } != nil)
      #expect(await scene.relayDials == 0)
    }
  }

  @Test func onATunnelTheLinkMovesToDirectWhenTheMacIsSeenNearby() async throws {
    try await Self.with(remembered: Self.itsOwn) { scene in
      #expect(await scene.link { $0 == .connected(.tunnel) } != nil)

      await scene.lan.join(scene.member)

      #expect(await scene.link { $0 == .connected(.direct) } != nil)
      await #expect(throws: FakeMac.served) { _ = try await scene.host.run(ListItems()) }
    }
  }
}
