import Foundation
import LociClient
import LociModel
import LociRemote
import Synchronization
import Testing

@Suite(.timeLimit(.minutes(1)))
struct PairedMacsTests {
  @Test func acceptingAnInviteAddsTheMacAndRemembersItAfterARestart() async throws {
    try await Client.withFolder { folder in
      let relay = LoopbackRelay()
      let studio = try await FakeMac("Mac Studio", on: relay, answer: .welcome)
      let phone = try Client(on: relay, folder: folder)
      await phone.paired.start()
      let invite = try #require(
        studio.invite(
          id: EntityID(), expires: Timestamp(millisecondsSince1970: Client.now.millisecondsSince1970 + 60_000)))

      let machine = try await phone.paired.accept(invite)

      #expect(machine == studio.machine)
      #expect(await until { studio.receivedVerdicts == [.allowed] })
      var macs = phone.paired.macs().makeAsyncIterator()
      #expect(await macs.next()?.map(\.machine) == [studio.machine])
      await phone.paired.stop()
      #expect(MachineFolder(root: folder.root).roster().map(\.machine) == [studio.machine])
    }
  }

  @Test func aPhonePairsAndOpensTheMacAsAPhoneUnderItsOwnName() async throws {
    try await Client.withFolder { folder in
      let relay = LoopbackRelay()
      let studio = try await FakeMac("Mac Studio", on: relay, answer: .welcome)
      let phone = try Client(on: relay, folder: folder)
      await phone.paired.start()
      let invite = try #require(
        studio.invite(
          id: EntityID(), expires: Timestamp(millisecondsSince1970: Client.now.millisecondsSince1970 + 60_000)))

      _ = try await phone.paired.accept(invite)

      #expect(await until { studio.callers.count >= 2 })
      #expect(studio.callers.allSatisfy { $0.id == .phone(phone.me.id) })
      #expect(
        studio.callers.allSatisfy { if case .phone(let caller, _) = $0 { caller.name == "iPhone" } else { false } })
      await phone.paired.stop()
    }
  }

  @Test func aMacTooOldToReadAPhoneIsReportedAsOlder() async throws {
    try await Client.withFolder { folder in
      let relay = LoopbackRelay()
      let studio = try await FakeMac("Mac Studio", on: relay, answer: .closeAsAnOlderMac)
      let phone = try Client(on: relay, folder: folder)
      let invite = try #require(
        studio.invite(
          id: EntityID(), expires: Timestamp(millisecondsSince1970: Client.now.millisecondsSince1970 + 60_000)))

      await #expect(throws: PairingFailure.olderMac) { _ = try await phone.paired.accept(invite) }
      #expect(await phone.paired.isEmpty)
    }
  }

  @Test func anExpiredInviteIsNotDialed() async throws {
    try await Client.withFolder { folder in
      let relay = LoopbackRelay()
      let studio = try await FakeMac("Mac Studio", on: relay, answer: .refuseAsUnknown)
      let phone = try Client(on: relay, folder: folder)
      let invite = try #require(studio.invite(id: EntityID(), expires: Client.now))

      await #expect(throws: PairingFailure.expired) { _ = try await phone.paired.accept(invite) }
      #expect(await relay.clientDials(to: studio.key.routeToken) == 0)
    }
  }

  @Test func aMacThatNoLongerKnowsThisDeviceLeavesTheRosterWithWhatWasKept() async throws {
    try await Client.withFolder { folder in
      let relay = LoopbackRelay()
      let studio = try await FakeMac("Mac Studio", on: relay, answer: .refuseAsUnknown)
      try folder.saveRoster([studio.peer])
      try folder.cache(Data("[]".utf8), as: ListItems.name, request: Data("{}".utf8), on: studio.machine.id)
      let phone = try Client(on: relay, folder: folder)
      let forgotten = Forgotten()

      await phone.paired.start { machine in forgotten.list.withLock { $0.append(machine) } }

      #expect(await until { forgotten.list.withLock { $0 } == [studio.machine.id] })
      #expect(await phone.paired.isEmpty)
      #expect(folder.roster().isEmpty)
      #expect(folder.cached(ListItems.name, request: Data("{}".utf8), on: studio.machine.id) == nil)
      await phone.paired.stop()
    }
  }
}

final class Forgotten: Sendable {
  let list = Mutex<[MachineID]>([])
}
