import Foundation
import LociClient
import LociModel
import LociRemote
import Synchronization
import Testing

@testable import LociHost

/// R-S13, R-S14: a phone pairs with a Mac by its invite, opens it, and is removed from it.
@Suite(.timeLimit(.minutes(1)))
struct PhonePairingTests {
  @Test func aScannedInvitePairsThePhoneWithoutMakingItAMac() async throws {
    try await TwoMacs.with { macs in
      let phone = try TestPhone("iPhone", relay: macs.relay, clock: macs.setting.clock)

      try await phone.pair(with: try await macs.studio.service.invite())

      let roster = await macs.roster(of: macs.studio) { $0.phones.map(\.phone) == [phone.phone] }
      #expect(roster?.paired.isEmpty == true)
      #expect(await macs.studio.awake.isKeptAwake)
    }
  }

  @Test func aPairedPhoneOpensTheMacAndLearnsWhatItUnderstands() async throws {
    try await TwoMacs.with { macs in
      let phone = try TestPhone("iPhone", relay: macs.relay, clock: macs.setting.clock)
      try await phone.pair(with: try await macs.studio.service.invite())
      _ = await macs.roster(of: macs.studio) { !$0.phones.isEmpty }

      let (session, greeted) = try await phone.open(macs.studio)
      let answer = await session.call(ListCourses.name, body: try WireCodec.encode(ListCourses()))

      #expect(greeted.peer == macs.studio.machine)
      #expect(greeted.peerCapabilities == Wire.capabilities)
      #expect(try WireCodec.reply([CourseEntry].self, from: answer.get()).isEmpty)
      await session.close()
    }
  }

  @Test func aPhoneThatIsNotPairedIsRefused() async throws {
    try await TwoMacs.with { macs in
      let phone = try TestPhone("iPhone", relay: macs.relay, clock: macs.setting.clock)

      await #expect(throws: GreetingError.refused(.unknown)) { _ = try await phone.open(macs.studio) }
    }
  }

  @Test func aPhoneCannotAskToPairNearby() async throws {
    try await TwoMacs.with { macs in
      let phone = try TestPhone("iPhone", relay: macs.relay, clock: macs.setting.clock)

      await #expect(throws: GreetingError.self) { _ = try await phone.dial(macs.studio.key.address, purpose: .pair) }
      #expect(await firstOf(macs.studio.service.requests(), within: .milliseconds(300)) { !$0.isEmpty } == nil)
    }
  }

  /// R-S14: the code is the same one-time link, so a used or expired one is refused for a phone too.
  @Test func anInviteWorksOnceForAPhone() async throws {
    try await TwoMacs.with { macs in
      let phone = try TestPhone("iPhone", relay: macs.relay, clock: macs.setting.clock)
      let other = try TestPhone("Other iPhone", relay: macs.relay, clock: macs.setting.clock)
      let invite = try await macs.studio.service.invite()
      try await phone.pair(with: invite)

      await #expect(throws: GreetingError.refused(.inviteUsed)) { try await other.pair(with: invite) }

      let late = try await macs.studio.service.invite()
      macs.setting.time.advance(seconds: 11 * 60)
      await #expect(throws: GreetingError.refused(.inviteExpired)) { try await other.pair(with: late) }
    }
  }

  @Test func aRemovedPhoneIsToldAtOnceAndCannotOpenTheMacAgain() async throws {
    try await TwoMacs.with { macs in
      let phone = try TestPhone("iPhone", relay: macs.relay, clock: macs.setting.clock)
      try await phone.pair(with: try await macs.studio.service.invite())
      _ = await macs.roster(of: macs.studio) { !$0.phones.isEmpty }
      let unpaired = Flag()
      let (session, _) = try await phone.open(macs.studio) { unpaired.set() }
      _ = await session.call(ListCourses.name, body: try WireCodec.encode(ListCourses()))

      await macs.studio.service.remove(phone.phone.id)
      await session.ended()

      #expect(unpaired.isSet)
      #expect(await macs.roster(of: macs.studio) { $0.phones.isEmpty } != nil)
      #expect(!(await macs.studio.awake.isKeptAwake))
      await #expect(throws: GreetingError.refused(.unknown)) { _ = try await phone.open(macs.studio) }
    }
  }

  @Test func aPairedPhoneIsStillPairedAfterTheMacStartsAgain() async throws {
    let relay = LoopbackRelay()
    try await TwoMacs.with(relay: relay) { macs in
      let phone = try TestPhone("iPhone", relay: relay)
      try await phone.pair(with: try await macs.studio.service.invite())
      _ = await macs.roster(of: macs.studio) { !$0.phones.isEmpty }
      await macs.studio.service.stop()

      let again = try await TwoMacs.mac(
        "Mac Studio", model: .studio, relay: relay, network: macs.network, agent: FakeAgent(), reusing: macs.studio)
      defer { Task { await again.service.stop() } }

      #expect(await firstOf(again.service.roster()) { $0.phones.map(\.phone) == [phone.phone] } != nil)
      await relay.registration(of: again.key.routeToken)
      var opened: Greeted?
      for _ in 0..<50 where opened == nil {
        opened = try? await phone.open(again).1
        if opened == nil { try await Task.sleep(for: .milliseconds(20)) }
      }
      #expect(opened?.peer == again.machine)
    }
  }
}

final class Flag: Sendable {
  private let value = Mutex(false)

  func set() {
    value.withLock { $0 = true }
  }

  var isSet: Bool { value.withLock { $0 } }
}
