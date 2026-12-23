import Foundation
import LociModel
import LociStore
import Synchronization
import Testing

@testable import LociHost

private enum SubscriptionCounters {
  private static let storage = Mutex<[UUID: Int]>([:])

  static func register() -> UUID {
    let id = UUID()
    storage.withLock { $0[id] = 0 }
    return id
  }

  static func bump(_ id: UUID) {
    storage.withLock { $0[id, default: 0] += 1 }
  }

  static func count(_ id: UUID) -> Int {
    storage.withLock { $0[id, default: 0] }
  }

  static func remove(_ id: UUID) {
    storage.withLock { _ = $0.removeValue(forKey: id) }
  }
}

private struct CountingSubscription<Inner: Subscription>: Subscription {
  static var name: String { "counting.\(Inner.name)" }

  let id: UUID
  let inner: Inner

  func value(from handler: any CommandHandler) async throws(HostError) -> Inner.Value {
    SubscriptionCounters.bump(id)
    return try await inner.value(from: handler)
  }

  func isAffected(by changes: Set<ContentChange>) -> Bool {
    inner.isAffected(by: changes)
  }
}

struct FollowerTests {
  @Test func translationAndItemMediaChangesLeaveMirrorsAndAllItemsAndStorageUseUntouched() async throws {
    let place = Place()
    defer { place.remove() }
    let world = TestWorld()
    let store = place.store
    let mirrorURL = place.root.deletingLastPathComponent().appending(path: "follower-mirror-\(UUID()).sqlite")
    defer { try? FileManager.default.removeItem(at: mirrorURL) }
    let database = try StoreDatabase.open(at: mirrorURL)
    let item = try Item(id: world.nextID(), kind: .article, title: "Original")
    try store.add(item, content: "Initial body text.")
    try database.rebuild(from: store)

    let hub = Hub(
      health: Health(database: .ready, readingStateLost: false, fileProblems: []), coalesceInterval: .zero)
    let follower = Follower(store: store, database: database, hub: hub)

    let host = try await LocalHost.start(root: place.root, database: place.database, environment: world.environment)
    let itemsID = SubscriptionCounters.register()
    let storageID = SubscriptionCounters.register()
    let pageID = SubscriptionCounters.register()
    defer {
      SubscriptionCounters.remove(itemsID)
      SubscriptionCounters.remove(storageID)
      SubscriptionCounters.remove(pageID)
    }

    let itemsStream = AsyncStream.makeStream(of: Feed<[Item]>.self)
    let storageStream = AsyncStream.makeStream(of: Feed<StorageReport>.self)
    let pageStream = AsyncStream.makeStream(of: Feed<ItemPage>.self)
    _ = await hub.attach(
      CountingSubscription(id: itemsID, inner: AllItems()), handler: host, continuation: itemsStream.continuation)
    _ = await hub.attach(
      CountingSubscription(id: storageID, inner: StorageUse()), handler: host,
      continuation: storageStream.continuation)
    _ = await hub.attach(
      CountingSubscription(id: pageID, inner: OneItem(item: item.id)), handler: host,
      continuation: pageStream.continuation)

    let initialItems = SubscriptionCounters.count(itemsID)
    let initialStorage = SubscriptionCounters.count(storageID)
    let initialPages = SubscriptionCounters.count(pageID)

    let updated = try Item(id: item.id, kind: .article, title: "Disk Only Change")
    try store.save(updated)

    await follower.follow([.translation(item.id)])
    await follower.follow([.itemMedia(item.id)])

    #expect(try database.items().map(\.title) == ["Original"])
    #expect(SubscriptionCounters.count(itemsID) == initialItems)
    #expect(SubscriptionCounters.count(storageID) == initialStorage)
    #expect(SubscriptionCounters.count(pageID) == initialPages + 2)

    await hub.stop()
    await host.close()
  }
}

struct HubTests {
  @Test func rapidBurstChangesCoalesceIntoLeadingAndTrailingRefreshes() async throws {
    try await withHost { host, _, _ in
      let item = try await host.run(AddTextItem(fileName: "burst.md", text: "# Burst\n\nBody.\n"))
      let hub = Hub(
        health: Health(database: .ready, readingStateLost: false, fileProblems: []),
        coalesceInterval: .milliseconds(300))
      let pageID = SubscriptionCounters.register()
      defer { SubscriptionCounters.remove(pageID) }
      let stream = AsyncStream.makeStream(of: Feed<ItemPage>.self)
      _ = await hub.attach(
        CountingSubscription(id: pageID, inner: OneItem(item: item.id)), handler: host,
        continuation: stream.continuation)

      let afterAttach = SubscriptionCounters.count(pageID)
      for _ in 0..<25 {
        await hub.refresh([.translation(item.id)])
      }
      #expect(SubscriptionCounters.count(pageID) == afterAttach + 1)

      let deadline = ContinuousClock.now + .seconds(2)
      while SubscriptionCounters.count(pageID) < afterAttach + 2 && ContinuousClock.now < deadline {
        try await Task.sleep(for: .milliseconds(25))
      }
      #expect(SubscriptionCounters.count(pageID) == afterAttach + 2)

      await hub.stop()
    }
  }
}

struct HostStartupSyncTests {
  @Test func coldRestartPicksUpExternalSingleFileEditWithoutRewritingUnchangedItems() async throws {
    let place = Place()
    defer { place.remove() }
    let world = TestWorld()

    let first = try await LocalHost.start(root: place.root, database: place.database, environment: world.environment)
    let kept = try await first.run(AddTextItem(fileName: "kept.md", text: "# Kept\n\nUnchanged content.\n"))
    let edited = try await first.run(AddTextItem(fileName: "edited.md", text: "# Edited\n\nBefore edit.\n"))
    _ = await value(first.subscribe(HealthReport())) { $0.database == .ready }
    await first.close()

    let editedFile = try place.store.itemFolder(edited.id).appending(path: "content.md")
    try Data("# Edited\n\nAfter external restart edit.\n".utf8).write(to: editedFile)

    let second = try await LocalHost.start(root: place.root, database: place.database, environment: world.environment)
    let ready = await value(second.subscribe(HealthReport())) { $0.database == .ready }
    #expect(ready != nil)
    #expect(try await second.run(Search(text: "external")).map(\.target) == [.item(edited.id)])
    #expect(try await second.run(ListItems()).map(\.id).sorted() == [kept.id, edited.id].sorted())
    await second.close()
  }
}
