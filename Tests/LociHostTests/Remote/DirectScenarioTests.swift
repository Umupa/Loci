import Foundation
import LociClient
import LociModel
import LociRemote
import Testing

@testable import LociHost

/// LD-S5, LD-S6, LD-S8 on the Mac's side: a phone on the same network pairs by code and is served directly,
/// the roster shows each phone's route, and the direct port gives nothing to a stranger.
@Suite(.timeLimit(.minutes(1)))
struct DirectScenarioTests {
  /// A phone that opens Macs with `PairedMacs`, on the studio's local network.
  struct LANPhone {
    let paired: PairedMacs
    let member: LoopbackLAN.Member
    let network: NetworkSwitch
    let place: Place
    let me: Phone
    /// How long the phone waits for a ping after the network changes.
    static let probe = Duration.milliseconds(300)

    init(_ macs: TwoMacs) async throws {
      let key = try DeviceKey()
      me = Phone(id: PhoneID(publicKey: key.publicKey), name: "iPhone")
      member = await macs.network.device()
      network = NetworkSwitch()
      place = Place()
      paired = PairedMacs(
        as: .phone(me), key: key,
        access: RelayAccess(
          relay: macs.relay.relay, dialer: macs.relay, heartbeat: TwoMacs.quick, backoff: TwoMacs.soon,
          clock: macs.setting.clock, random: { 0 }),
        direct: DirectAccess(discovery: member, changes: network, patience: .milliseconds(300), probe: Self.probe),
        folder: MachineFolder(root: place.root), now: { Timestamp(.now) })
      await paired.start()
    }

    func stop() async {
      await paired.stop()
      place.remove()
    }

    /// Pairs by the code with the studio, allowing or declining on the studio.
    func pair(with macs: TwoMacs, allow: Bool) async throws -> PairingStep? {
      let studio = try #require(await firstOf(paired.nearby()) { !$0.isEmpty }?.first)
      var steps = paired.pair(with: studio).makeAsyncIterator()
      guard case .code(let shown) = await steps.next() else { return nil }
      let request = try #require(await firstOf(macs.studio.service.requests()) { !$0.isEmpty }?.first)
      #expect(request.from == .phone(me))
      #expect(request.code == shown)
      await macs.studio.service.answer(request.id, allow: allow)
      return await steps.next()
    }
  }

  static func withPhone(_ body: (TwoMacs, LANPhone) async throws -> Void) async throws {
    try await TwoMacs.with(setting: TwoMacs.Setting(sameNetwork: true)) { macs in
      let phone = try await LANPhone(macs)
      do {
        try await body(macs, phone)
      } catch {
        await phone.stop()
        throw error
      }
      await phone.stop()
    }
  }

  @Test func aPhoneOnTheSameNetworkPairsByCodeOnceTheMacAllows() async throws {
    try await Self.withPhone { macs, phone in
      let step = try await phone.pair(with: macs, allow: true)
      #expect(step == .paired(macs.studio.machine))

      let roster = await macs.roster(of: macs.studio) { $0.phones.first?.route == .direct }
      #expect(roster?.phones.map(\.phone) == [phone.me])
      #expect(await firstOf(phone.paired.macs()) { $0.first?.link == .connected(.direct) } != nil)
      #expect(await macs.studio.awake.isKeptAwake)
    }
  }

  @Test func aDeclinedPhoneIsNotPaired() async throws {
    try await Self.withPhone { macs, phone in
      let step = try await phone.pair(with: macs, allow: false)
      #expect(step == .failed(.declined))

      #expect(await macs.roster(of: macs.studio) { _ in true }?.phones.isEmpty == true)
      #expect(await firstOf(phone.paired.macs()) { _ in true }?.isEmpty == true)
    }
  }

  @Test func theRosterShowsWhichRouteEachPhoneIsOnNow() async throws {
    try await Self.withPhone { macs, phone in
      _ = try await phone.pair(with: macs, allow: true)
      #expect(await macs.roster(of: macs.studio) { $0.phones.first?.route == .direct } != nil)

      await macs.network.leave(phone.member)
      await phone.network.change()
      let clock = macs.setting.clock
      try #require(await until { clock.remainingSleeps.contains(LANPhone.probe) })
      clock.advance(by: LANPhone.probe)

      #expect(await macs.roster(of: macs.studio) { $0.phones.first?.route == .relay } != nil)
      await phone.paired.stop()
      #expect(await macs.roster(of: macs.studio) { $0.phones.first.map { $0.route == nil } ?? false } != nil)
    }
  }

  @Test func aStrangerOnTheDirectPortIsRefusedAfterTheHandshake() async throws {
    try await TwoMacs.with(setting: TwoMacs.Setting(sameNetwork: true)) { macs in
      let stranger = try DeviceKey()
      let member = await macs.network.device()
      let studio = try #require(await firstOf(member.browse()) { !$0.isEmpty }?.first)

      await #expect(throws: GreetingError.refused(.unknown)) {
        _ = try await Greeting.dial(
          try await member.dial(studio), as: stranger,
          phone: Phone(id: PhoneID(publicKey: stranger.publicKey), name: "Stranger"), to: macs.studio.key.address,
          purpose: .open(.control))
      }
    }
  }

  @Test func whatCrossesTheDirectConnectionIsOnlyCiphertext() async throws {
    try await Self.withPhone { macs, phone in
      _ = try await phone.pair(with: macs, allow: true)
      _ = await firstOf(phone.paired.macs()) { $0.first?.link == .connected(.direct) }
      let marker = "lan-only-plaintext-7f3a"

      _ = try await phone.paired.open(macs.studio.machine.id).run(AddTextItem(fileName: "note.md", text: marker))

      let traffic = await macs.network.traffic
      #expect(!traffic.isEmpty)
      #expect(!traffic.contains { $0.range(of: Data(marker.utf8)) != nil })
    }
  }

  @Test func anInviteIsTakenOnlyThroughTheRelay() async throws {
    try await TwoMacs.with(setting: TwoMacs.Setting(sameNetwork: true)) { macs in
      let invite = try await macs.studio.service.invite()
      let caller = try TestPhone("iPhone", relay: macs.relay, clock: macs.setting.clock)
      let member = await macs.network.device()
      let studio = try #require(await firstOf(member.browse()) { !$0.isEmpty }?.first)

      await #expect(throws: GreetingError.self) {
        _ = try await Greeting.dial(
          try await member.dial(studio), as: caller.key, phone: caller.phone, to: invite.address,
          purpose: .invite(invite.id), preSharedKey: invite.secret)
      }
      try await caller.pair(with: invite)

      #expect(await macs.roster(of: macs.studio) { $0.phones.map(\.phone) == [caller.phone] } != nil)
    }
  }
}
