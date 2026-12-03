import Foundation
import LociClient
import LociModel
import Synchronization
import Testing

/// IP-S31 to IP-S35: links shared to Loci wait in the shared folder until a Mac takes them.
struct SharedLinkTests {
  static let studio = MachineID(publicKey: Data(repeating: 1, count: 32))
  static let now = Timestamp(millisecondsSince1970: 1_800_000_000_000)

  static func link(_ path: String, why: String? = nil, on machine: MachineID = studio) -> SharedLink {
    SharedLink(id: EntityID(), machine: machine, url: URL(string: "https://example.com/\(path)")!, why: why, at: now)
  }

  /// Answers `AddLink` from a script and records what it was sent; `ListItems` lists `library`.
  final class LibraryHost: LociModel.Host {
    let answers: Mutex<[HostError?]>
    let library: [URL]
    let added = Mutex<[(url: URL, why: String?)]>([])
    let listed = Mutex(0)

    init(_ answers: [HostError?] = [], library: [URL] = []) {
      self.answers = Mutex(answers)
      self.library = library
    }

    func run<C: Command>(_ command: C) async throws(HostError) -> C.Reply {
      if command is ListItems {
        listed.withLock { $0 += 1 }
        let items = library.compactMap { try? Item(id: EntityID(), kind: .article, title: "t", source: $0) }
        guard let reply = items as? C.Reply else { throw .invalidRequest("no reply") }
        return reply
      }
      guard let add = command as? AddLink else { throw .invalidRequest("only links") }
      let answer = answers.withLock { $0.isEmpty ? nil : $0.removeFirst() }
      if let answer { throw answer }
      added.withLock { $0.append((add.url, add.why)) }
      guard let item = try? Item(id: EntityID(), kind: .article, title: "t", source: add.url),
        let reply = item as? C.Reply
      else { throw .invalidRequest("no reply") }
      return reply
    }

    func subscribe<S: Subscription>(_ subscription: S) -> AsyncStream<Feed<S.Value>> { AsyncStream { $0.finish() } }
    func upload(_ file: LocalFile) async throws(HostError) -> Upload { throw .offline }
    func upload(_ bytes: Data, named name: String) async throws(HostError) -> Upload { throw .offline }
    func localFile(_ place: LocalPlace) async -> LocalFile? { nil }
    func modelSettingsAccess() async -> (any ModelSettingsAccess)? { nil }
  }

  @Test func sharedLinksWaitInTheFolderInTheOrderTheyWereShared() throws {
    try MachineFolderTests.withFolder { folder in
      try folder.queue(Self.link("a", why: "for the talk"))
      try folder.queue(Self.link("b"))

      let waiting = MachineFolder(root: folder.root).shares()
      #expect(waiting.map(\.url.lastPathComponent) == ["a", "b"])
      #expect(waiting.first?.why == "for the talk")
    }
  }

  @Test func sendingAddsEachLinkWithItsSentenceAndEmptiesTheQueue() async throws {
    try await Client.withFolder { folder in
      try folder.queue(Self.link("a", why: "for the talk"))
      try folder.queue(Self.link("b"))
      let host = LibraryHost()

      await ShareSender.send(from: folder, on: Self.studio, to: host)

      #expect(host.added.withLock { $0.map(\.url.lastPathComponent) } == ["a", "b"])
      #expect(host.added.withLock { $0.map(\.why) } == ["for the talk", nil])
      #expect(folder.shares().isEmpty)
    }
  }

  @Test func whileTheMacIsOfflineEveryLinkKeepsWaiting() async throws {
    try await Client.withFolder { folder in
      try folder.queue(Self.link("a"))
      try folder.queue(Self.link("b"))

      await ShareSender.send(from: folder, on: Self.studio, to: LibraryHost([.offline]))

      #expect(folder.shares().map(\.url.lastPathComponent) == ["a", "b"])
      #expect(folder.shares().allSatisfy { $0.failure == nil })
    }
  }

  @Test func aLinkTheMacRefusesStaysWithItsReasonUntilTriedAgain() async throws {
    try await Client.withFolder { folder in
      try folder.queue(Self.link("a"))
      let refused = HostError.invalidRequest("not a page")

      await ShareSender.send(from: folder, on: Self.studio, to: LibraryHost([refused]))
      #expect(folder.shares().first?.failure == refused)

      let again = LibraryHost()
      await ShareSender.send(from: folder, on: Self.studio, to: again)
      #expect(again.added.withLock { $0.isEmpty })

      try folder.retry(folder.shares()[0].id)
      await ShareSender.send(from: folder, on: Self.studio, to: again)
      #expect(again.added.withLock { $0.count } == 1)
      #expect(folder.shares().isEmpty)
    }
  }

  @Test func aLinkThatMayHaveArrivedIsNotAddedTwice() async throws {
    try await Client.withFolder { folder in
      let arrived = Self.link("arrived")
      let lost = Self.link("lost")
      try folder.queue(arrived)
      try folder.queue(lost)
      try folder.markAttempted(arrived.id)
      try folder.markAttempted(lost.id)
      let host = LibraryHost(library: [arrived.url])

      await ShareSender.send(from: folder, on: Self.studio, to: host)

      #expect(host.added.withLock { $0.map(\.url) } == [lost.url])
      #expect(folder.shares().isEmpty)
    }
  }

  @Test func aLinkNeverSentIsAddedWithoutAskingTheLibrary() async throws {
    try await Client.withFolder { folder in
      let link = Self.link("again")
      try folder.queue(link)
      let host = LibraryHost(library: [link.url])

      await ShareSender.send(from: folder, on: Self.studio, to: host)

      #expect(host.listed.withLock { $0 } == 0)
      #expect(host.added.withLock { $0.count } == 1)
    }
  }

  @Test func deliveringOneMarksItAttemptedBeforeTheMacAnswers() async throws {
    try await Client.withFolder { folder in
      let link = Self.link("a")
      try folder.queue(link)

      await ShareSender.deliver(link.id, from: folder, to: LibraryHost([.storage("disk full")]))

      #expect(folder.shares().first?.attempted == true)
      #expect(folder.shares().first?.failure == nil)
    }
  }

  @Test func deliveringOneTakesItOffTheQueueOnceTheMacHasIt() async throws {
    try await Client.withFolder { folder in
      let link = Self.link("a")
      try folder.queue(link)

      await ShareSender.deliver(link.id, from: folder, to: LibraryHost())

      #expect(folder.shares().isEmpty)
    }
  }

  @Test func linksForAnotherMacAreLeftForIt() async throws {
    try await Client.withFolder { folder in
      let other = MachineID(publicKey: Data(repeating: 2, count: 32))
      try folder.queue(Self.link("a", on: other))
      let host = LibraryHost()

      await ShareSender.send(from: folder, on: Self.studio, to: host)

      #expect(host.added.withLock { $0.isEmpty })
      #expect(folder.shares().count == 1)
    }
  }

  @Test func aRemovedLinkIsGone() throws {
    try MachineFolderTests.withFolder { folder in
      let link = Self.link("a")
      try folder.queue(link)
      try folder.remove(link.id)
      #expect(folder.shares().isEmpty)
    }
  }
}
