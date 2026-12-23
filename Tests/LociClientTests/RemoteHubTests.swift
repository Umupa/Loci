import Foundation
import LociModel
import LociRemote
import Synchronization
import Testing

@testable import LociClient

@Suite(.timeLimit(.minutes(1)))
struct RemoteHubTests {
  private static let ready = Health(database: .ready, readingStateLost: false, fileProblems: [])

  @Test func concurrentSubscribersAcrossOpenedHostsShareOneWireSubscription() async throws {
    try await Client.withFolder { folder in
      let relay = LoopbackRelay()
      let feed: @Sendable (String) -> Data? = { name in
        name == HealthReport.name ? try? WireCodec.encode(Feed.value(Self.ready)) : nil
      }
      let studio = try await FakeMac("Mac Studio", on: relay, answer: .welcome, feed: feed)
      try folder.saveRoster([studio.peer])
      let phone = try Client(on: relay, folder: folder)
      await phone.paired.start()
      #expect(await Self.connected(phone.paired, to: studio.machine.id))

      let firstHost = phone.paired.open(studio.machine.id)
      let secondHost = phone.paired.open(studio.machine.id)
      let firstStream = firstHost.subscribe(HealthReport())
      let secondStream = secondHost.subscribe(HealthReport())
      var first = firstStream.makeAsyncIterator()
      var second = secondStream.makeAsyncIterator()

      #expect(await first.next() == .value(Self.ready))
      #expect(await second.next() == .value(Self.ready))
      #expect(studio.requests.filter { $0 == HealthReport.name }.count == 1)
      await phone.paired.stop()
    }
  }

  @Test func resubscribingHitsTheWarmInMemoryCacheWithoutDiskOrNetwork() async throws {
    try await Client.withFolder { folder in
      let relay = LoopbackRelay()
      let allowWire = Mutex(true)
      let feed: @Sendable (String) -> Data? = { name in
        guard name == HealthReport.name, allowWire.withLock({ $0 }) else { return nil }
        return try? WireCodec.encode(Feed.value(Self.ready))
      }
      let studio = try await FakeMac("Mac Studio", on: relay, answer: .welcome, feed: feed)
      try folder.saveRoster([studio.peer])
      let phone = try Client(on: relay, folder: folder)
      await phone.paired.start()
      #expect(await Self.connected(phone.paired, to: studio.machine.id))

      do {
        var first = phone.paired.open(studio.machine.id).subscribe(HealthReport()).makeAsyncIterator()
        #expect(await first.next() == .value(Self.ready))
      }

      let cacheDir = folder.root.appending(path: "Machines").appending(path: studio.machine.id.fingerprint)
        .appending(path: "cache")
      try? FileManager.default.removeItem(at: cacheDir)
      allowWire.withLock { $0 = false }

      var second = phone.paired.open(studio.machine.id).subscribe(HealthReport()).makeAsyncIterator()
      #expect(await second.next() == .value(Self.ready))
      await phone.paired.stop()
    }
  }

  @Test func deliveredValuesReachSubscribersBeforeCachePersistenceFinishes() async throws {
    try await Client.withFolder { folder in
      let relay = LoopbackRelay()
      let feed: @Sendable (String) -> Data? = { name in
        name == HealthReport.name ? try? WireCodec.encode(Feed.value(Self.ready)) : nil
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
      let request = try WireCodec.encode(HealthReport())

      var healths = host.subscribe(HealthReport()).makeAsyncIterator()
      #expect(await healths.next() == .value(Self.ready))
      #expect(folder.cached(HealthReport.name, request: request, on: machine) == nil)

      await gate.release()
      #expect(await until { folder.cached(HealthReport.name, request: request, on: machine) != nil })
      await phone.paired.stop()
    }
  }

  @Test func evictingIdleEntriesPastCapacityDropsTheOldestWarmValue() async throws {
    try await Client.withFolder { folder in
      let relay = LoopbackRelay()
      let feed: @Sendable (String) -> Data? = { name in
        switch name {
        case HealthReport.name: try? WireCodec.encode(Feed.value(Self.ready))
        case AllJobs.name: try? WireCodec.encode(Feed.value([Job]()))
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

      try await warm(HealthReport())
      try await warm(AllJobs())
      try await warm(AllItems())

      let before = studio.requests.filter { $0 == HealthReport.name }.count
      try await warm(HealthReport())
      let after = studio.requests.filter { $0 == HealthReport.name }.count
      #expect(after == before + 1)

      await hub.stop()
      await phone.paired.stop()
    }
  }

  @Test func concurrentAttachAndDetachNeverCorruptSubscriberCountOrLeakEntries() async throws {
    try await Client.withFolder { folder in
      let relay = LoopbackRelay()
      let feed: @Sendable (String) -> Data? = { name in
        name == HealthReport.name ? try? WireCodec.encode(Feed.value(Self.ready)) : nil
      }
      let studio = try await FakeMac("Mac Studio", on: relay, answer: .welcome, feed: feed)
      try folder.saveRoster([studio.peer])
      let phone = try Client(on: relay, folder: folder)
      await phone.paired.start()
      #expect(await Self.connected(phone.paired, to: studio.machine.id))

      let link = try #require(await phone.paired.link(to: studio.machine.id))
      let hub = RemoteHub(capacity: 8)
      let machine = studio.machine.id
      let request = try WireCodec.encode(HealthReport())
      let hubKey = RemoteSubscriptionKey(name: HealthReport.name, request: request)

      await withTaskGroup(of: Feed<Health>?.self) { group in
        for _ in 0..<40 {
          group.addTask {
            let (stream, continuation) = AsyncStream<Feed<Health>>.makeStream()
            let token = await hub.attach(
              HealthReport(), request: request, key: request, machine: machine, folder: folder, link: link,
              keep: { _, _, _ in }, continuation: continuation)
            var iterator = stream.makeAsyncIterator()
            let received = await iterator.next()
            await hub.detach(hubKey, token: token)
            await hub.detach(hubKey, token: token)
            return received
          }
        }
        for await received in group {
          #expect(received == .value(Self.ready))
        }
      }

      #expect(await hub.activeEntryCount == 0)
      #expect(await hub.subscriberCount(for: hubKey) == 0)
      #expect(await hub.idleEntryCount == 1)

      let (stream, continuation) = AsyncStream<Feed<Health>>.makeStream()
      let token = await hub.attach(
        HealthReport(), request: request, key: request, machine: machine, folder: folder, link: link,
        keep: { _, _, _ in }, continuation: continuation)
      var iterator = stream.makeAsyncIterator()
      #expect(await iterator.next() == .value(Self.ready))
      #expect(await hub.subscriberCount(for: hubKey) == 1)
      await hub.detach(hubKey, token: token)
      #expect(await hub.activeEntryCount == 0)

      await hub.stop()
      await phone.paired.stop()
    }
  }

  @Test func cacheWriterPrunesDrainedEntriesAfterCoalesceWindow() async throws {
    try await Client.withFolder { folder in
      let machine = MachineFolderTests.peer("Mac Studio", key: 9).machine.id
      let writer = RemoteCacheWriter(coalesceInterval: .milliseconds(30))
      let saved = Mutex<[String: [Data]]>([:])
      let keep: RemoteHost.Keep = { body, name, _ in
        saved.withLock { $0[name, default: []].append(body) }
      }

      let firstKey = Data("first".utf8)
      let secondKey = Data("second".utf8)
      await writer.schedule(
        body: Data("v1".utf8), name: HealthReport.name, key: firstKey, isDelta: false, machine: machine,
        folder: folder, keep: keep)
      await writer.schedule(
        body: Data("d1".utf8), name: AllJobs.name, key: secondKey, isDelta: true, machine: machine,
        folder: folder, keep: keep)
      #expect(await until { saved.withLock { $0[AllJobs.name]?.last == Data("d1".utf8) } })

      await writer.schedule(
        body: Data("d2".utf8), name: AllJobs.name, key: secondKey, isDelta: true, machine: machine,
        folder: folder, keep: keep)
      await writer.schedule(
        body: Data("d3".utf8), name: AllJobs.name, key: secondKey, isDelta: true, machine: machine,
        folder: folder, keep: keep)

      #expect(await until { saved.withLock { $0[AllJobs.name]?.last == Data("d3".utf8) } })
      #expect(saved.withLock { $0[HealthReport.name] } == [Data("v1".utf8)])
      #expect(await until { await writer.entryCount == 0 })

      await writer.schedule(
        body: Data("v2".utf8), name: HealthReport.name, key: firstKey, isDelta: false, machine: machine,
        folder: folder, keep: keep)
      #expect(await until { saved.withLock { $0[HealthReport.name]?.last == Data("v2".utf8) } })
      #expect(await until { await writer.entryCount == 0 })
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
