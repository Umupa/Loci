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

  /// R-S9: the studio's own window and the laptop follow the same library changes.
  @Test func bothMacsSeeTheSameLibrary() async throws {
    try await TwoMacs.with { macs in
      try await macs.pair()
      let remote = macs.laptop.service.open(macs.studio.machine.id)

      let added = try await remote.run(AddTextItem(fileName: "cfs.md", text: "# CFS\n"))

      let here = try #require(await value(macs.studio.local.subscribe(AllItems())) { $0.map(\.id) == [added.id] })
      let there = try #require(await value(remote.subscribe(AllItems())) { $0.map(\.id) == [added.id] })
      #expect(here == there)
      #expect(try await macs.laptop.local.listItems().isEmpty)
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

      await macs.studio.service.stop()
      #expect(await macs.connected(macs.laptop, to: macs.studio, link: .offline))

      #expect(try await remote.run(ListItems()) == page)
      #expect(await value(remote.subscribe(AllItems())) { $0.map(\.id) == [item.id] } != nil)
      await #expect(throws: HostError.offline) {
        _ = try await remote.run(AddTextItem(fileName: "new.md", text: "# New"))
      }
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

      _ = try await remote.run(AddTextItem(fileName: "scheduler.md", text: "# Linux scheduler\n\nCFS details\n"))

      let seen = await macs.relay.traffic.reduce(Data(), +)
      #expect(seen.range(of: Data("Linux scheduler".utf8)) == nil)
      #expect(seen.range(of: Data("CFS details".utf8)) == nil)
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

  /// R-S6: bytes go on their own connection (after the invite and the control connection), so a large
  /// reply does not hold up the library.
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
