import Foundation
import LociModel
import LociRemote
import Synchronization
import Testing

@testable import LociClient

@Suite(.timeLimit(.minutes(1)))
struct RemoteHubTests {
  @Test func concurrentSubscribersAcrossOpenedHostsShareOneWireSubscription() async throws {
    try await Client.withFolder { folder in
      let relay = LoopbackRelay()
      let feed: @Sendable (String) -> Data? = { name in
        name == CompanionName.name ? try? WireCodec.encode(Feed.value("小满")) : nil
      }
      let studio = try await FakeMac("Mac Studio", on: relay, answer: .welcome, feed: feed)
      try folder.saveRoster([studio.peer])
      let phone = try Client(on: relay, folder: folder)
      await phone.paired.start()
      #expect(await Self.connected(phone.paired, to: studio.machine.id))

      let firstHost = phone.paired.open(studio.machine.id)
      let secondHost = phone.paired.open(studio.machine.id)
      let firstStream = firstHost.subscribe(CompanionName())
      let secondStream = secondHost.subscribe(CompanionName())
      var first = firstStream.makeAsyncIterator()
      var second = secondStream.makeAsyncIterator()

      #expect(await first.next() == .value("小满"))
      #expect(await second.next() == .value("小满"))
      #expect(studio.requests.filter { $0 == CompanionName.name }.count == 1)
      await phone.paired.stop()
    }
  }

  @Test func resubscribingHitsTheWarmInMemoryCacheWithoutDiskOrNetwork() async throws {
    try await Client.withFolder { folder in
      let relay = LoopbackRelay()
      let allowWire = Mutex(true)
      let feed: @Sendable (String) -> Data? = { name in
        guard name == CompanionName.name, allowWire.withLock({ $0 }) else { return nil }
        return try? WireCodec.encode(Feed.value("小满"))
      }
      let studio = try await FakeMac("Mac Studio", on: relay, answer: .welcome, feed: feed)
      try folder.saveRoster([studio.peer])
      let phone = try Client(on: relay, folder: folder)
      await phone.paired.start()
      #expect(await Self.connected(phone.paired, to: studio.machine.id))

      do {
        var first = phone.paired.open(studio.machine.id).subscribe(CompanionName()).makeAsyncIterator()
        #expect(await first.next() == .value("小满"))
      }

      let cacheDir = folder.root.appending(path: "Machines").appending(path: studio.machine.id.fingerprint)
        .appending(path: "cache")
      try? FileManager.default.removeItem(at: cacheDir)
      allowWire.withLock { $0 = false }

      var second = phone.paired.open(studio.machine.id).subscribe(CompanionName()).makeAsyncIterator()
      #expect(await second.next() == .value("小满"))
      await phone.paired.stop()
    }
  }

  @Test func deliveredValuesReachSubscribersBeforeCachePersistenceFinishes() async throws {
    try await Client.withFolder { folder in
      let relay = LoopbackRelay()
      let feed: @Sendable (String) -> Data? = { name in
        name == CompanionName.name ? try? WireCodec.encode(Feed.value("小满")) : nil
      }
      let studio = try await FakeMac("Mac Studio", on: relay, answer: .welcome, feed: feed)
      try folder.saveRoster([studio.peer])
      let phone = try Client(on: relay, folder: folder)
      await phone.paired.start()
      #expect(await Self.connected(phone.paired, to: studio.machine.id))

      let link = try #require(await phone.paired.link(to: studio.machine.id))
      let gate = WriteGate()
      let machine = studio.machine.id
      let host = RemoteHost(
        machine: machine, folder: folder, link: { link },
        keep: { body, name, request in
          await gate.wait()
          try? folder.cache(body, as: name, request: request, on: machine)
        })
      let request = try WireCodec.encode(CompanionName())

      var names = host.subscribe(CompanionName()).makeAsyncIterator()
      #expect(await names.next() == .value("小满"))
      #expect(folder.cached(CompanionName.name, request: request, on: machine) == nil)

      await gate.release()
      #expect(await until { folder.cached(CompanionName.name, request: request, on: machine) != nil })
      await phone.paired.stop()
    }
  }

  @Test func evictingIdleEntriesPastCapacityDropsTheOldestWarmValue() async throws {
    try await Client.withFolder { folder in
      let relay = LoopbackRelay()
      let feed: @Sendable (String) -> Data? = { name in
        switch name {
        case CompanionName.name: try? WireCodec.encode(Feed.value("小满"))
        case WatchProjects.name: try? WireCodec.encode(Feed.value(ProjectBar(projects: [])))
        case AllItems.name: try? WireCodec.encode(Feed.value([Item]()))
        default: nil
        }
      }
      let studio = try await FakeMac("Mac Studio", on: relay, answer: .welcome, feed: feed)
      try folder.saveRoster([studio.peer])
      let phone = try Client(on: relay, folder: folder)
      await phone.paired.start()
      #expect(await Self.connected(phone.paired, to: studio.machine.id))

      let link = try #require(await phone.paired.link(to: studio.machine.id))
      let hub = RemoteHub(capacity: 2)
      let machine = studio.machine.id

      func warm<S: Subscription>(_ subscription: S) async throws {
        let request = try WireCodec.encode(subscription)
        let hubKey = RemoteSubscriptionKey(name: S.name, request: request)
        let (stream, continuation) = AsyncStream<Feed<S.Value>>.makeStream()
        let token = await hub.attach(
          subscription, request: request, key: request, machine: machine, folder: folder, link: link,
          keep: { _, _, _ in }, continuation: continuation)
        var iterator = stream.makeAsyncIterator()
        _ = await iterator.next()
        await hub.detach(hubKey, token: token)
      }

      try await warm(CompanionName())
      try await warm(WatchProjects())
      try await warm(AllItems())

      let before = studio.requests.filter { $0 == CompanionName.name }.count
      try await warm(CompanionName())
      let after = studio.requests.filter { $0 == CompanionName.name }.count
      #expect(after == before + 1)

      await hub.stop()
      await phone.paired.stop()
    }
  }

  private static func connected(_ paired: PairedMacs, to machine: MachineID) async -> Bool {
    await until {
      await paired.link(to: machine)?.currentControl != nil
    }
  }
}

private actor WriteGate {
  private var released = false
  private var waiters: [CheckedContinuation<Void, Never>] = []

  func wait() async {
    guard !released else { return }
    await withCheckedContinuation { waiters.append($0) }
  }

  func release() {
    released = true
    let pending = waiters
    waiters = []
    for waiter in pending { waiter.resume() }
  }
}
