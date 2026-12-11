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
    var tokens: Set<Int>
  }

  static let cacheCapacity = 64

  private let capacity: Int
  private var entries: [RemoteSubscriptionKey: Entry] = [:]
  private var idle: [RemoteSubscriptionKey: any RemoteWatching] = [:]
  private var idleOrder: [RemoteSubscriptionKey] = []
  private var nextSubscriber = 0
  let cacheWriter: RemoteCacheWriter

  init(capacity: Int = cacheCapacity, coalesceInterval: Duration = .milliseconds(500)) {
    self.capacity = max(capacity, 0)
    cacheWriter = RemoteCacheWriter(coalesceInterval: coalesceInterval)
  }

  var activeEntryCount: Int { entries.count }
  var idleEntryCount: Int { idle.count }

  func subscriberCount(for key: RemoteSubscriptionKey) -> Int {
    entries[key]?.tokens.count ?? 0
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
      existing.tokens.insert(token)
      entries[hubKey] = existing
      watcher = shared
    } else if let retained = takeIdle(for: hubKey) as? RemoteWatcher<S> {
      entries[hubKey] = Entry(watcher: retained, tokens: [token])
      watcher = retained
    } else {
      watcher = RemoteWatcher<S>(
        request: request, key: key, machine: machine, folder: folder, link: link, keep: keep,
        cacheWriter: cacheWriter)
      entries[hubKey] = Entry(watcher: watcher, tokens: [token])
    }
    await watcher.add(token: token, continuation: continuation)
    return token
  }

  func detach(_ hubKey: RemoteSubscriptionKey, token: Int) async {
    guard let existing = entries[hubKey], existing.tokens.contains(token) else { return }
    let watcher = existing.watcher
    let retain = await watcher.remove(token: token)
    guard var current = entries[hubKey], current.watcher === watcher, current.tokens.remove(token) != nil else {
      return
    }
    if !current.tokens.isEmpty {
      entries[hubKey] = current
      return
    }
    entries[hubKey] = nil
    if retain {
      retainIdle(watcher, for: hubKey)
    }
  }

  /// Drops idle cached entries of `name`, such as lessons after a course is deleted or restored.
  func invalidate(name: String) {
    idleOrder.removeAll { key in
      guard key.name == name else { return false }
      idle.removeValue(forKey: key)
      return true
    }
  }

  /// Stops every active subscription, forgets every cached value, and stops pending cache writes.
  func stop() async {
    let active = entries.values.map(\.watcher)
    let cached = Array(idle.values)
    entries = [:]
    idle = [:]
    idleOrder = []
    for watcher in active { await watcher.finish() }
    for watcher in cached { await watcher.finish() }
    await cacheWriter.stop()
  }

  private func retainIdle(_ watcher: any RemoteWatching, for key: RemoteSubscriptionKey) {
    guard capacity > 0 else { return }
    if let existing = idleOrder.firstIndex(of: key) {
      idleOrder.remove(at: existing)
    }
    idle[key] = watcher
    idleOrder.append(key)
    while idleOrder.count > capacity {
      let evicted = idleOrder.removeFirst()
      idle.removeValue(forKey: evicted)
    }
  }

  private func takeIdle(for key: RemoteSubscriptionKey) -> (any RemoteWatching)? {
    guard let watcher = idle.removeValue(forKey: key) else { return nil }
    if let index = idleOrder.firstIndex(of: key) { idleOrder.remove(at: index) }
    return watcher
  }
}

private protocol RemoteWatching: Actor {
  func remove(token: Int) async -> Bool
  func finish() async
}

/// One shared wire subscription on a `PeerLink`: one `RemoteFollower` feeds every subscriber and retains the last
/// delivered value while idle in `RemoteHub`.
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
  private var stopped = false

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
    guard !stopped else {
      continuation.finish()
      return
    }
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
    stopped = true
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
    guard !stopped, self.generation == generation, !subscribers.isEmpty else { return }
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
/// Rapid deltas for the same subscription coalesce and flush at most once per `coalesceInterval`, and idle
/// entries are pruned once their coalescing window expires.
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
    var taskID: UInt64 = 0
    var task: Task<Void, Never>?
  }

  private let clock = ContinuousClock()
  private let coalesceInterval: Duration
  private var entries: [RemoteSubscriptionKey: Entry] = [:]
  private var nextTaskID: UInt64 = 0

  init(coalesceInterval: Duration = .milliseconds(500)) {
    self.coalesceInterval = coalesceInterval
  }

  var entryCount: Int { entries.count }

  func schedule(
    body: Data, name: String, key: Data, isDelta: Bool, machine: MachineID, folder: MachineFolder,
    keep: @escaping RemoteHost.Keep
  ) {
    let cacheKey = RemoteSubscriptionKey(name: name, request: key)
    var entry = entries[cacheKey] ?? Entry()
    entry.latest = Pending(body: body, name: name, key: key, machine: machine, folder: folder, keep: keep)
    let now = clock.now
    if isDelta, let last = entry.lastSavedAt {
      let target = last.advanced(by: coalesceInterval)
      entry.waitUntil = target > now ? target : nil
    } else {
      entry.waitUntil = nil
      if !entry.writing {
        entry.task?.cancel()
        entry.task = nil
      }
    }
    if entry.task == nil {
      nextTaskID &+= 1
      let id = nextTaskID
      entry.taskID = id
      entry.task = Task { await self.drain(cacheKey, taskID: id) }
    }
    entries[cacheKey] = entry
  }

  func stop() {
    let tasks = entries.values.compactMap(\.task)
    entries = [:]
    for task in tasks { task.cancel() }
  }

  private func drain(_ cacheKey: RemoteSubscriptionKey, taskID: UInt64) async {
    while !Task.isCancelled {
      guard var entry = entries[cacheKey], entry.taskID == taskID else { return }
      if entry.latest == nil {
        if let last = entry.lastSavedAt {
          let remaining = clock.now.duration(to: last.advanced(by: coalesceInterval))
          if remaining > .zero {
            try? await Task.sleep(for: remaining)
            continue
          }
        }
        if entries[cacheKey]?.taskID == taskID, entries[cacheKey]?.latest == nil {
          entries[cacheKey] = nil
        }
        return
      }
      if let until = entry.waitUntil {
        let remaining = clock.now.duration(to: until)
        if remaining > .zero {
          try? await Task.sleep(for: remaining)
          continue
        }
      }
      guard let pending = entry.latest else { continue }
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
      if var updated = entries[cacheKey], updated.taskID == taskID {
        updated.writing = false
        updated.lastSavedAt = clock.now
        entries[cacheKey] = updated
      }
    }
  }
}
