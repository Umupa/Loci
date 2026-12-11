import Foundation
import LociModel

/// Identifies one subscription stream on a paired Mac by its wire name and canonical request bytes.
package struct RemoteSubscriptionKey: Hashable, Sendable {
  let name: String
  let request: Data
}

/// Shares active wire subscriptions across every caller on one `PeerLink` and retains recent values in a
/// bounded LRU so switching back to a project, panel page, or chart span yields from memory at once.
package actor RemoteHub {
  private struct Entry {
    let watcher: any RemoteWatching
    var subscribers: Int
  }

  static let cacheCapacity = 64

  private let capacity: Int
  private var entries: [RemoteSubscriptionKey: Entry] = [:]
  private var idleOrder: [RemoteSubscriptionKey] = []
  private var nextSubscriber = 0
  let cacheWriter = RemoteCacheWriter()

  init(capacity: Int = cacheCapacity) {
    self.capacity = max(capacity, 0)
  }

  func attach<S: Subscription>(
    _ subscription: S, request: Data, key: Data, machine: MachineID, folder: MachineFolder, link: PeerLink,
    keep: @escaping RemoteHost.Keep, continuation: AsyncStream<Feed<S.Value>>.Continuation
  ) async -> Int {
    nextSubscriber += 1
    let token = nextSubscriber
    let hubKey = RemoteSubscriptionKey(name: S.name, request: request)
    let watcher: RemoteWatcher<S>
    if var existing = entries[hubKey], let shared = existing.watcher as? RemoteWatcher<S> {
      existing.subscribers += 1
      entries[hubKey] = existing
      idleOrder.removeAll { $0 == hubKey }
      watcher = shared
    } else {
      watcher = RemoteWatcher<S>(
        request: request, key: key, machine: machine, folder: folder, link: link, keep: keep,
        cacheWriter: cacheWriter)
      entries[hubKey] = Entry(watcher: watcher, subscribers: 1)
    }
    await watcher.add(token: token, continuation: continuation)
    return token
  }

  func detach(_ hubKey: RemoteSubscriptionKey, token: Int) async {
    guard var existing = entries[hubKey] else { return }
    existing.subscribers -= 1
    let watcher = existing.watcher
    let retain = await watcher.remove(token: token)
    if existing.subscribers > 0 {
      entries[hubKey] = existing
      return
    }
    guard retain else {
      entries[hubKey] = nil
      idleOrder.removeAll { $0 == hubKey }
      return
    }
    entries[hubKey] = existing
    idleOrder.removeAll { $0 == hubKey }
    idleOrder.append(hubKey)
    while idleOrder.count > capacity {
      let oldest = idleOrder.removeFirst()
      if entries[oldest]?.subscribers == 0 { entries[oldest] = nil }
    }
  }

  /// Drops idle cached entries of `name`, such as lessons after a course is deleted or restored.
  func invalidate(name: String) {
    idleOrder.removeAll { key in
      guard key.name == name else { return false }
      if entries[key]?.subscribers == 0 { entries[key] = nil }
      return true
    }
  }

  /// Stops every active subscription, forgets every cached value, and stops pending cache writes.
  func stop() async {
    let active = entries.values.map(\.watcher)
    entries = [:]
    idleOrder = []
    for watcher in active { await watcher.finish() }
    await cacheWriter.stop()
  }
}

private protocol RemoteWatching: Actor {
  func remove(token: Int) async -> Bool
  func finish() async
}

/// One shared wire subscription on a `PeerLink`: one `RemoteFollower` feeds every subscriber, deduplicating
/// unchanged values and retaining the last value while idle in `RemoteHub`.
private actor RemoteWatcher<S: Subscription>: RemoteWatching {
  private let request: Data
  private let key: Data
  private let machine: MachineID
  private let folder: MachineFolder
  private let link: PeerLink
  private let keep: RemoteHost.Keep
  private let cacheWriter: RemoteCacheWriter
  private var subscribers: [Int: AsyncStream<Feed<S.Value>>.Continuation] = [:]
  private var last: Feed<S.Value>?
  private var following: Task<Void, Never>?
  private var generation = 0

  init(
    request: Data, key: Data, machine: MachineID, folder: MachineFolder, link: PeerLink,
    keep: @escaping RemoteHost.Keep, cacheWriter: RemoteCacheWriter
  ) {
    self.request = request
    self.key = key
    self.machine = machine
    self.folder = folder
    self.link = link
    self.keep = keep
    self.cacheWriter = cacheWriter
  }

  func add(token: Int, continuation: AsyncStream<Feed<S.Value>>.Continuation) {
    subscribers[token] = continuation
    if let missing = RemoteFollower<S>.missingCourse(key, in: folder, on: machine) {
      last = missing
    }
    if let last { continuation.yield(last) }
    guard following == nil else { return }
    generation += 1
    let current = generation
    let warm: Bool
    if case .value = last { warm = true } else { warm = false }
    following = Task { await self.follow(generation: current, hasWarmValue: warm) }
  }

  func remove(token: Int) -> Bool {
    subscribers[token] = nil
    guard subscribers.isEmpty else { return false }
    following?.cancel()
    following = nil
    if case .value = last { return true }
    last = nil
    return false
  }

  func finish() {
    following?.cancel()
    following = nil
    last = nil
    let closing = subscribers.values
    subscribers = [:]
    for continuation in closing { continuation.finish() }
  }

  private func follow(generation: Int, hasWarmValue: Bool) async {
    let follower = RemoteFollower<S>(
      request: request, key: key, machine: machine, folder: folder, link: link, keep: keep,
      cacheWriter: cacheWriter, hasWarmValue: hasWarmValue,
      deliver: { [weak self] feed in await self?.deliver(feed, generation: generation) })
    await follower.follow()
    ended(generation: generation)
  }

  private func deliver(_ feed: Feed<S.Value>, generation: Int) {
    guard self.generation == generation, !subscribers.isEmpty else { return }
    last = feed
    for continuation in subscribers.values { continuation.yield(feed) }
  }

  private func ended(generation: Int) {
    guard self.generation == generation else { return }
    following = nil
    let closing = subscribers.values
    subscribers = [:]
    for continuation in closing { continuation.finish() }
  }
}

/// Persists decoded subscription snapshots off the receive loop so UI delivery never waits for disk writes.
/// Rapid deltas for the same subscription coalesce and flush at most once every half second.
actor RemoteCacheWriter {
  private struct Pending {
    let body: Data
    let name: String
    let key: Data
    let machine: MachineID
    let folder: MachineFolder
    let keep: RemoteHost.Keep
  }

  private struct Entry {
    var lastSavedAt: ContinuousClock.Instant?
    var waitUntil: ContinuousClock.Instant?
    var latest: Pending?
    var writing = false
    var task: Task<Void, Never>?
  }

  private let clock = ContinuousClock()
  private var entries: [RemoteSubscriptionKey: Entry] = [:]

  func schedule(
    body: Data, name: String, key: Data, isDelta: Bool, machine: MachineID, folder: MachineFolder,
    keep: @escaping RemoteHost.Keep
  ) {
    let cacheKey = RemoteSubscriptionKey(name: name, request: key)
    var entry = entries[cacheKey] ?? Entry()
    entry.latest = Pending(body: body, name: name, key: key, machine: machine, folder: folder, keep: keep)
    let now = clock.now
    if isDelta, let last = entry.lastSavedAt {
      let target = last.advanced(by: .milliseconds(500))
      entry.waitUntil = target > now ? target : nil
    } else {
      entry.waitUntil = nil
      if !entry.writing {
        entry.task?.cancel()
        entry.task = nil
      }
    }
    if entry.task == nil {
      entry.task = Task { await self.drain(cacheKey) }
    }
    entries[cacheKey] = entry
  }

  func stop() {
    let tasks = entries.values.compactMap(\.task)
    entries = [:]
    for task in tasks { task.cancel() }
  }

  private func drain(_ cacheKey: RemoteSubscriptionKey) async {
    while !Task.isCancelled {
      guard var entry = entries[cacheKey], entry.latest != nil else {
        entries[cacheKey]?.task = nil
        return
      }
      if let until = entry.waitUntil {
        let remaining = clock.now.duration(to: until)
        if remaining > .zero {
          try? await Task.sleep(for: remaining)
          continue
        }
      }
      guard let pending = entry.latest else {
        entries[cacheKey]?.task = nil
        return
      }
      entry.latest = nil
      entry.waitUntil = nil
      entry.writing = true
      entries[cacheKey] = entry
      if pending.name == WatchCourses.name || pending.name == WatchCourse.name {
        await RemoteCourseCache.observe(
          pending.body, as: pending.name, request: pending.key,
          previous: pending.folder.cached(pending.name, request: pending.key, on: pending.machine),
          keep: pending.keep)
      }
      await pending.keep(pending.body, pending.name, pending.key)
      if var updated = entries[cacheKey] {
        updated.writing = false
        updated.lastSavedAt = clock.now
        entries[cacheKey] = updated
      }
    }
  }
}
