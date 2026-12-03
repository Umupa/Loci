import Foundation
import LociClient
import LociModel
import LociRemote
import Testing

/// IP-S92, IP-S93: which of several paired Macs the phone shows.
@Suite(.timeLimit(.minutes(1)))
struct ChosenMacTests {
  static let studio = MachineFolderTests.peer("Mac Studio", key: 1)
  static let mini = MachineFolderTests.peer("Mac mini", key: 2)

  static func shown(_ paired: PairedMacs) async -> ShownMacs? {
    var shown = paired.shown().makeAsyncIterator()
    return await shown.next()
  }

  @Test func theFirstPairedMacIsShownWhenNoneWasChosen() async throws {
    try await Client.withFolder { folder in
      try folder.saveRoster([Self.studio, Self.mini])
      let phone = try Client(on: LoopbackRelay(), folder: folder)

      #expect(await Self.shown(phone.paired)?.current?.machine == Self.studio.machine)
    }
  }

  @Test func aChosenMacStaysShownAfterARestart() async throws {
    try await Client.withFolder { folder in
      try folder.saveRoster([Self.studio, Self.mini])
      let phone = try Client(on: LoopbackRelay(), folder: folder)

      await phone.paired.choose(Self.mini.machine.id)

      #expect(await Self.shown(phone.paired)?.current?.machine == Self.mini.machine)
      let restarted = try Client(on: LoopbackRelay(), folder: folder)
      #expect(await Self.shown(restarted.paired)?.current?.machine == Self.mini.machine)
    }
  }

  @Test func removingTheShownMacShowsTheOneLeft() async throws {
    try await Client.withFolder { folder in
      try folder.saveRoster([Self.studio, Self.mini])
      let phone = try Client(on: LoopbackRelay(), folder: folder)
      await phone.paired.choose(Self.mini.machine.id)

      await phone.paired.remove(Self.mini.machine.id)

      let shown = await Self.shown(phone.paired)
      #expect(shown?.macs.map(\.machine) == [Self.studio.machine])
      #expect(shown?.current?.machine == Self.studio.machine)
      #expect(folder.chosenMac() == Self.studio.machine.id)
    }
  }

  @Test func removingTheLastMacShowsNone() async throws {
    try await Client.withFolder { folder in
      try folder.saveRoster([Self.studio])
      let phone = try Client(on: LoopbackRelay(), folder: folder)

      await phone.paired.remove(Self.studio.machine.id)

      #expect(await Self.shown(phone.paired)?.current == nil)
      #expect(folder.chosenMac() == nil)
    }
  }

  @Test func choosingAMacThatIsNotPairedChangesNothing() async throws {
    try await Client.withFolder { folder in
      try folder.saveRoster([Self.studio])
      let phone = try Client(on: LoopbackRelay(), folder: folder)

      await phone.paired.choose(Self.mini.machine.id)

      #expect(await Self.shown(phone.paired)?.current?.machine == Self.studio.machine)
      #expect(folder.chosenMac() == nil)
    }
  }

  @Test func aMacJustPairedIsShown() async throws {
    try await Client.withFolder { folder in
      try folder.saveRoster([Self.studio])
      let relay = LoopbackRelay()
      let mini = try await FakeMac("Mac mini", on: relay, answer: .welcome)
      let phone = try Client(on: relay, folder: folder)
      await phone.paired.start()
      let invite = try #require(
        mini.invite(
          id: EntityID(), expires: Timestamp(millisecondsSince1970: Client.now.millisecondsSince1970 + 60_000)))

      _ = try await phone.paired.accept(invite)

      #expect(await Self.shown(phone.paired)?.current?.machine == mini.machine)
      await phone.paired.stop()
    }
  }
}
