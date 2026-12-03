import Foundation
import LociClient
import LociModel
import LociRemote
import LociTestSupport
import Testing

@testable import LociHost

/// R-S5, R-S6, R-S7, R-S9, R-S11: working on another Mac through the relay.
@Suite(.timeLimit(.minutes(1)))
struct RemoteHostScenarioTests {
  static func settled(_ host: any LociModel.Host, prompts: Int) async -> Conversation? {
    await value(host.subscribe(OneConversation(.main))) { conversation in
      conversation.turn == nil
        && conversation.messages.count { if case .prompt = $0.body { true } else { false } } == prompts
    }
  }

  /// R-S5: Loci on the studio answers the laptop, and the reply streams in while it is written.
  @Test func theOtherMacsLociAnswersAndTheReplyStreamsIn() async throws {
    try await TwoMacs.with(agent: FakeAgent { _ in .hang }) { macs in
      try await macs.pair()
      let studio = macs.laptop.service.open(macs.studio.machine.id)

      _ = try await studio.run(SendMessage(to: .main, text: "Hi"))

      let partial = await value(studio.subscribe(OneConversation(.main))) { conversation in
        conversation.turn?.messages.contains { if case .reply(let text) = $0.body { text == "Working" } else { false } }
          == true
      }
      #expect(partial != nil)
      _ = try await studio.run(StopTurn(in: .main))
      #expect(await Self.settled(studio, prompts: 1) != nil)
    }
  }

  /// HL-S2, HL-S6: a thought on a whole item and a highlight over a picture reach the other Mac intact.
  @Test func wholeThoughtsAndPicturesTravelToTheOtherMac() async throws {
    try await TwoMacs.with { macs in
      try await macs.pair()
      let remote = macs.laptop.service.open(macs.studio.machine.id)
      let item = try await remote.run(AddTextItem(fileName: "raft.md", text: "# Raft\n\nterm and index\n"))

      _ = try await remote.run(SetWholeThought(item: item.id, thought: "Leases"))
      _ = try await remote.run(
        AddNote(
          locator: .item(item.id, .quote(try TextQuote("term"))), excerpt: "term", pictures: ["images/a.png"]))

      let notes = await value(remote.subscribe(NotesOn(content: .item(item.id)))) { $0.count == 2 }
      #expect(notes?.first?.isWhole == true)
      #expect(notes?.last?.pictures == ["images/a.png"])
    }
  }

  /// A Mac on an older Loci answers a command it does not know in its own words; this Mac says it is older.
  @Test func aCommandAnOlderMacDoesNotKnowSaysTheMacIsOlder() async throws {
    try await withHost { host, _, _ in
      do throws(HostError) {
        _ = try await WireCodec.run("note.someday", body: Data("{}".utf8), on: host)
        Issue.record("an unknown command ran")
      } catch {
        #expect(WireCodec.answered(error, to: "note.someday") == .olderMac)
        #expect(WireCodec.answered(error, to: "note.other") == error)
        #expect(WireCodec.answered(.offline, to: "note.someday") == .offline)
      }
    }
  }

  /// R-S9: the studio's own window and the laptop follow the same conversation.
  @Test func bothMacsSeeTheSameConversation() async throws {
    try await TwoMacs.with { macs in
      try await macs.pair()
      let remote = macs.laptop.service.open(macs.studio.machine.id)

      _ = try await remote.run(SendMessage(to: .main, text: "Hi"))

      let here = try #require(await Self.settled(macs.studio.local, prompts: 1))
      let there = try #require(await Self.settled(remote, prompts: 1))
      #expect(here.messages == there.messages)
      #expect(try await macs.laptop.local.conversation(.main).entries.isEmpty)
    }
  }

  /// Loci lives on its Mac: the laptop sees and changes the studio's Loci, and its own stays as it was.
  @Test func theOtherMacsLociIsTheOneOnThatMac() async throws {
    try await TwoMacs.with { macs in
      try await macs.pair()
      let remote = macs.laptop.service.open(macs.studio.machine.id)

      _ = try await remote.run(SaveSoul(core: "You are the studio's Loci."))

      let there = await value(remote.subscribe(LociHome())) { $0.soul.core == "You are the studio's Loci." }
      #expect(there != nil)
      let soul = "agent/SOUL.md"
      let studio = try String(contentsOf: macs.studio.place.root.appending(path: soul), encoding: .utf8)
      let laptop = try String(contentsOf: macs.laptop.place.root.appending(path: soul), encoding: .utf8)
      #expect(studio.contains("You are the studio's Loci."))
      #expect(!laptop.contains("the studio's"))
      #expect(await remote.localFile(.agentFolder) == nil)
    }
  }

  @Test func renamingAPairedLibrarysCompanionChangesOnlyThatLibrary() async throws {
    try await TwoMacs.with { macs in
      try await macs.pair()
      let remote = macs.laptop.service.open(macs.studio.machine.id)
      let names = remote.subscribe(CompanionName())
      #expect(await value(names) { $0.isEmpty } == "")

      _ = try await remote.run(RenameCompanion("小满"))

      #expect(await value(names) { $0 == "小满" } == "小满")
      #expect(try await macs.studio.local.companionName() == "小满")
      #expect(try await macs.laptop.local.companionName().isEmpty)
    }
  }

  @Test func aSubscriptionFollowsTheMacAcrossARelayRestart() async throws {
    try await TwoMacs.with { macs in
      try await macs.pair()
      let remote = macs.laptop.service.open(macs.studio.machine.id)
      let items = remote.subscribe(AllItems())
      #expect(await value(items) { $0.isEmpty } != nil)

      await macs.relay.restart()
      #expect(await macs.connected(macs.laptop, to: macs.studio))
      _ = try await macs.studio.local.run(AddTextItem(fileName: "cfs.md", text: "# CFS"))

      #expect(await macs.whilePausesPass { await value(items) { $0.count == 1 } } != nil)
    }
  }

  /// R-S7: while the studio is away, what the laptop saw is still there, and writing fails plainly.
  @Test func whileAMacIsOfflineWhatWasSeenCanStillBeRead() async throws {
    try await TwoMacs.with { macs in
      try await macs.pair()
      let remote = macs.laptop.service.open(macs.studio.machine.id)
      let item = try await remote.run(AddTextItem(fileName: "cfs.md", text: "# CFS"))
      #expect(await value(remote.subscribe(AllItems())) { $0.count == 1 } != nil)
      let page = try await remote.run(ListItems())
      _ = try await remote.run(SendMessage(to: .main, text: "Hi"))
      let said = try #require(await Self.settled(remote, prompts: 1))

      await macs.studio.service.stop()
      #expect(await macs.connected(macs.laptop, to: macs.studio, link: .offline))

      #expect(try await remote.run(ListItems()) == page)
      #expect(await value(remote.subscribe(AllItems())) { $0.map(\.id) == [item.id] } != nil)
      #expect(await value(remote.subscribe(OneConversation(.main))) { $0.messages == said.messages } != nil)
      await #expect(throws: HostError.offline) { _ = try await remote.run(SendMessage(to: .main, text: "Hi")) }
    }
  }

  @Test func whatWasNeverSeenIsUnavailableWhileOffline() async throws {
    try await TwoMacs.with { macs in
      try await macs.pair()
      let remote = macs.laptop.service.open(macs.studio.machine.id)
      await macs.studio.service.stop()
      #expect(await macs.connected(macs.laptop, to: macs.studio, link: .offline))

      await #expect(throws: HostError.offline) { _ = try await remote.run(ListItems()) }
      #expect(await first(remote.subscribe(AllItems())) { $0 == .unavailable(.offline) } != nil)
    }
  }

  /// R-S11: the relay carries only ciphertext.
  @Test func theRelaySeesNoTextFromTheMacs() async throws {
    try await TwoMacs.with { macs in
      try await macs.pair()
      let remote = macs.laptop.service.open(macs.studio.machine.id)

      _ = try await remote.run(SendMessage(to: .main, text: "Teach me the Linux scheduler"))
      _ = try #require(await Self.settled(remote, prompts: 1))

      let seen = await macs.relay.traffic.reduce(Data(), +)
      #expect(seen.range(of: Data("Linux scheduler".utf8)) == nil)
      #expect(seen.range(of: Data("Hello there.".utf8)) == nil)
      #expect(seen.range(of: Data("Mac Studio".utf8)) == nil)
    }
  }

  @Test func aFileOnThisMacIsSentToTheOtherBeforeItIsImported() async throws {
    try await TwoMacs.with { macs in
      try await macs.pair()
      let remote = macs.laptop.service.open(macs.studio.machine.id)
      let file = macs.laptop.place.root.appending(path: ".outside/notes.txt")
      try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
      try Data(repeating: 7, count: 700_000).write(to: file)

      let upload = try await remote.upload(LocalFile(file))

      await #expect(throws: HostError.invalidRequest("notes.txt is not a video or audio file")) {
        _ = try await remote.run(ImportMediaFile(upload: upload, mode: .copy))
      }
      await #expect(throws: HostError.self) { _ = try await remote.run(ImportMediaFile(upload: upload, mode: .link)) }
      #expect(await remote.localFile(.dataFolder) == nil)
    }
  }

  /// PI-S7: a picture pasted on this Mac is sent to the other with the message, and read back from there.
  @Test func aPicturePastedHereIsSentToTheOtherMacAndShownFromThere() async throws {
    try await TwoMacs.with { macs in
      try await macs.pair()
      let remote = macs.laptop.service.open(macs.studio.machine.id)

      let upload = try await remote.upload(ChatPictureScenarioTests.png, named: "pasted.png")
      _ = try await remote.run(SendMessage(to: .main, text: "看看这张", pictures: [upload]))

      let conversation = try #require(await Self.settled(remote, prompts: 1))
      let pictures = conversation.messages.compactMap {
        if case .prompt(let prompt) = $0.body { prompt.pictures } else { nil }
      }
      let picture = try #require(pictures.first?.first)
      #expect(picture.id == upload.id)
      #expect(try await remote.run(ReadChatPicture(in: .main, named: picture.name)) == ChatPictureScenarioTests.png)
    }
  }

  /// R-S6: bytes go on their own connection (after the invite and the control connection), so a large
  /// reply does not hold up the conversation.
  @Test func bytesAndCommandsTravelOnSeparateConnections() async throws {
    try await TwoMacs.with(setting: TwoMacs.Setting(clock: ManualClock())) { macs in
      try await macs.pair()
      let remote = macs.laptop.service.open(macs.studio.machine.id)
      let item = try await remote.run(AddTextItem(fileName: "cfs.md", text: "# CFS"))

      async let image = try? remote.run(ReadItemImage(item: item.id, name: "missing.png"))
      for _ in 0..<5 { _ = try await remote.run(ListItems()) }
      _ = await image

      let dials = await macs.relay.clientDials(to: macs.studio.key.routeToken)
      #expect(dials == 3)
    }
  }
}
