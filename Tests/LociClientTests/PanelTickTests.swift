import Foundation
import LociClient
import LociModel
import Synchronization
import Testing

/// IP-S26: ticks made in a widget wait in the shared folder and reach the Mac when the app does.
struct PanelTickTests {
  static let studio = MachineID(publicKey: Data(repeating: 1, count: 32))

  static func tick(_ item: String, done: Bool = true, panel: String = "desk") -> PanelTick {
    PanelTick(
      machine: studio, panel: PanelRef(panel), section: "today",
      item: PanelItem(id: item, text: item, by: .you, done: done))
  }

  /// Answers `EditPanel` from a script, one answer per call, and records what it was sent.
  final class EditingHost: LociModel.Host {
    let answers: Mutex<[HostError?]>
    let sent = Mutex<[(panel: PanelRef, edit: PanelEdit)]>([])

    init(_ answers: [HostError?]) {
      self.answers = Mutex(answers)
    }

    func run<C: Command>(_ command: C) async throws(HostError) -> C.Reply {
      guard let edit = command as? EditPanel, let done = Done() as? C.Reply else { throw .invalidRequest("only edits") }
      let answer = answers.withLock { $0.isEmpty ? nil : $0.removeFirst() }
      if let answer { throw answer }
      sent.withLock { $0.append((edit.ref, edit.edit)) }
      return done
    }

    func subscribe<S: Subscription>(_ subscription: S) -> AsyncStream<Feed<S.Value>> { AsyncStream { $0.finish() } }
    func upload(_ file: LocalFile) async throws(HostError) -> Upload { throw .offline }
    func upload(_ bytes: Data, named name: String) async throws(HostError) -> Upload { throw .offline }
    func localFile(_ place: LocalPlace) async -> LocalFile? { nil }
    func modelSettingsAccess() async -> (any ModelSettingsAccess)? { nil }
  }

  @Test func ticksWaitInTheFolderInTheOrderTheyWereMade() throws {
    try MachineFolderTests.withFolder { folder in
      try folder.queue(Self.tick("a"))
      try folder.queue(Self.tick("b", done: false))

      #expect(MachineFolder(root: folder.root).ticks().map(\.item.id) == ["a", "b"])
      #expect(folder.ticks().map(\.item.done) == [true, false])
    }
  }

  @Test func theSameItemTickedTwiceWaitsOnceAsItWasLeft() throws {
    try MachineFolderTests.withFolder { folder in
      try folder.queue(Self.tick("a"))
      try folder.queue(Self.tick("a", done: false))

      #expect(folder.ticks().map(\.item.done) == [false])
    }
  }

  @Test func sendingDeliversEveryTickAsAnEditAndEmptiesTheQueue() async throws {
    try await Client.withFolder { folder in
      try folder.queue(Self.tick("a"))
      try folder.queue(Self.tick("b"))
      let host = EditingHost([])

      await TickSender.send(from: folder, on: Self.studio, to: host)

      #expect(host.sent.withLock { $0.map(\.panel) } == [PanelRef("desk"), PanelRef("desk")])
      #expect(
        host.sent.withLock { $0.map(\.edit) } == [
          .put(Self.tick("a").item, section: "today", at: nil), .put(Self.tick("b").item, section: "today", at: nil),
        ])
      #expect(folder.ticks().isEmpty)
    }
  }

  @Test func whileTheMacIsOfflineTheTicksKeepWaiting() async throws {
    try await Client.withFolder { folder in
      try folder.queue(Self.tick("a"))
      try folder.queue(Self.tick("b"))
      let host = EditingHost([nil, .offline])

      await TickSender.send(from: folder, on: Self.studio, to: host)

      #expect(host.sent.withLock { $0.count } == 1)
      #expect(folder.ticks().map(\.item.id) == ["b"])
    }
  }

  @Test func aTickForAPanelThatIsGoneIsDropped() async throws {
    try await Client.withFolder { folder in
      try folder.queue(Self.tick("a", panel: "gone"))
      try folder.queue(Self.tick("b"))
      let host = EditingHost([.notFound("gone"), nil])

      await TickSender.send(from: folder, on: Self.studio, to: host)

      #expect(host.sent.withLock { $0.map(\.edit) } == [.put(Self.tick("b").item, section: "today", at: nil)])
      #expect(folder.ticks().isEmpty)
    }
  }

  @Test func ticksForAnotherMacAreLeftForIt() async throws {
    try await Client.withFolder { folder in
      let other = MachineID(publicKey: Data(repeating: 2, count: 32))
      try folder.queue(
        PanelTick(
          machine: other, panel: PanelRef("desk"), section: "today", item: PanelItem(id: "x", text: "x", by: .you)))
      let host = EditingHost([])

      await TickSender.send(from: folder, on: Self.studio, to: host)

      #expect(host.sent.withLock { $0.isEmpty })
      #expect(folder.ticks().map(\.machine) == [other])
    }
  }

  @Test func theGlanceIsKeptAndReadBack() throws {
    try MachineFolderTests.withFolder { folder in
      #expect(folder.glance() == nil)
      try folder.keepGlance(Data("glance".utf8))
      #expect(MachineFolder(root: folder.root).glance() == Data("glance".utf8))
    }
  }
}
