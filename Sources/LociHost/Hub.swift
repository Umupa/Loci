import Foundation
import LociModel

/// The host's only mutable state: who is subscribed, the current health, the background tasks, and the
/// files handed over for commands still to come.
actor Hub {
  private struct Entry {
    let watcher: any Refreshing
    var subscribers: Int
  }

  private static let warmLimit = 64

  private var entries: [AnyHashable: Entry] = [:]
  private var warm: [AnyHashable: any Refreshing] = [:]
  private var warmOrder: [AnyHashable] = []
  private var uploads: [EntityID: URL] = [:]
  private var nextSubscriber = 0
  private var health: Health
  private var tasks: [Task<Void, Never>] = []

  init(health: Health) {
    self.health = health
  }

  func current() -> Health { health }

  func attach<S: Subscription>(
    _ subscription: S, handler: any CommandHandler, continuation: AsyncStream<Feed<S.Value>>.Continuation
  ) async -> Int {
    nextSubscriber += 1
    let token = nextSubscriber
    let key = AnyHashable(subscription)
    let watcher: Watcher<S>
    if var existing = entries[key], let shared = existing.watcher as? Watcher<S> {
      existing.subscribers += 1
      entries[key] = existing
      watcher = shared
    } else if let retained = takeWarm(for: key) as? Watcher<S> {
      entries[key] = Entry(watcher: retained, subscribers: 1)
      watcher = retained
    } else {
      watcher = Watcher(subscription, handler: handler)
      entries[key] = Entry(watcher: watcher, subscribers: 1)
    }
    let needsInitial = await watcher.add(token: token, continuation: continuation)
    if needsInitial { await watcher.refresh() }
    return token
  }

  func detach<S: Subscription>(_ subscription: S, token: Int) async {
    let key = AnyHashable(subscription)
    guard let existing = entries[key] else { return }
    let watcher = existing.watcher
    await watcher.remove(token: token)
    guard var current = entries[key], current.watcher === watcher else { return }
    current.subscribers -= 1
    if current.subscribers <= 0 {
      entries[key] = nil
      retainWarm(watcher, for: key)
    } else {
      entries[key] = current
    }
  }

  private func retainWarm(_ watcher: any Refreshing, for key: AnyHashable) {
    if let existing = warmOrder.firstIndex(of: key) {
      warmOrder.remove(at: existing)
    }
    warm[key] = watcher
    warmOrder.append(key)
    while warmOrder.count > Self.warmLimit {
      let evicted = warmOrder.removeFirst()
      warm.removeValue(forKey: evicted)
    }
  }

  private func takeWarm(for key: AnyHashable) -> (any Refreshing)? {
    guard let watcher = warm.removeValue(forKey: key) else { return nil }
    if let index = warmOrder.firstIndex(of: key) { warmOrder.remove(at: index) }
    return watcher
  }

  func keep(_ file: URL, as upload: EntityID) {
    uploads[upload] = file
  }

  /// The file an upload names, once; a second command with the same upload finds nothing.
  func takeUpload(_ upload: EntityID) -> URL? {
    uploads.removeValue(forKey: upload)
  }

  func hold(_ task: Task<Void, Never>) {
    tasks.append(task)
  }

  /// Cancels the background work and returns once it has ended, so nothing writes to the database after, and
  /// ends every subscription, whose values would no longer change.
  func stop() async {
    let active = entries.values.map(\.watcher)
    let retained = Array(warm.values)
    entries = [:]
    warm = [:]
    warmOrder = []
    for watcher in active { await watcher.finish() }
    for watcher in retained { await watcher.finish() }
    let stopping = tasks
    tasks = []
    for task in stopping { task.cancel() }
    for task in stopping { await task.value }
  }

  /// A full rebuild knows every problem there is.
  func rebuilt(problems: [FileProblem]) {
    health = Health(database: .ready, readingStateLost: health.readingStateLost, fileProblems: problems)
  }

  /// Following changes re-reads only some files, so only their owners' problems are replaced.
  func followed(_ changes: Set<ContentChange>, problems: [FileProblem]) {
    if changes.contains(.everything) {
      rebuilt(problems: problems)
      return
    }
    let reread = Set(changes.compactMap(\.problemSubject))
    let kept = health.fileProblems.filter {
      guard let subject = $0.subject else { return true }
      if case .notes(.lesson(let course, _)) = subject, reread.contains(.course(course)) { return false }
      return !reread.contains(subject)
    }
    health = Health(database: health.database, readingStateLost: health.readingStateLost, fileProblems: kept + problems)
  }

  func failed(_ reason: String) {
    health = Health(
      database: .failed(reason), readingStateLost: health.readingStateLost, fileProblems: health.fileProblems)
  }

  /// Recomputes every active subscription the changes could affect, and marks retained idle watchers dirty
  /// without recomputing them until a subscriber re-attaches.
  func refresh(_ changes: Set<ContentChange>) async {
    let affectedActive = entries.values.map(\.watcher).filter { $0.isAffected(by: changes) }
    let affectedWarm = warm.values.filter { $0.isAffected(by: changes) }
    guard !affectedActive.isEmpty || !affectedWarm.isEmpty else { return }
    await withTaskGroup(of: Void.self) { group in
      for watcher in affectedWarm { group.addTask { await watcher.markDirty() } }
      for watcher in affectedActive { group.addTask { await watcher.refresh() } }
    }
  }
}

extension ContentChange {
  var problemSubject: FileProblem.Subject? {
    switch self {
    case .item(let id): .item(id)
    case .course(let id): .course(id)
    case .courseActivity: nil
    case .notes(let content): .notes(content)
    case .everything, .reading, .job, .media, .conversation, .turnEnded, .review, .loci, .runtime, .agentModels,
      .timers, .connectors, .projects, .projectSeen, .panels, .source, .nextUps, .follows:
      nil
    }
  }
}

protocol Refreshing: Actor {
  nonisolated func isAffected(by changes: Set<ContentChange>) -> Bool
  func refresh() async
  func markDirty() async
  func remove(token: Int) async
  /// Ends every subscriber's stream.
  func finish() async
}

/// One shared subscription: computes the value once when affected and fans it out to every subscriber.
actor Watcher<S: Subscription>: Refreshing {
  private let subscription: S
  private let handler: any CommandHandler
  private var subscribers: [Int: AsyncStream<Feed<S.Value>>.Continuation] = [:]
  private var last: Feed<S.Value>?
  private var refreshing = false
  private var dirty = false
  private var waiters: [CheckedContinuation<Void, Never>] = []

  init(_ subscription: S, handler: any CommandHandler) {
    self.subscription = subscription
    self.handler = handler
  }

  nonisolated func isAffected(by changes: Set<ContentChange>) -> Bool {
    subscription.isAffected(by: changes)
  }

  func add(token: Int, continuation: AsyncStream<Feed<S.Value>>.Continuation) -> Bool {
    let wasIdle = subscribers.isEmpty
    subscribers[token] = continuation
    if wasIdle, case .unavailable = last {
      last = nil
    }
    if let last {
      continuation.yield(last)
      return false
    }
    return true
  }

  func remove(token: Int) {
    subscribers[token] = nil
    if subscribers.isEmpty, case .unavailable = last {
      last = nil
    }
  }

  /// Drops the cached value while idle so the next subscriber recomputes; refreshes if a subscriber raced in.
  func markDirty() async {
    last = nil
    if refreshing {
      dirty = true
      return
    }
    if !subscribers.isEmpty {
      await refresh()
    }
  }

  func finish() {
    let closing = subscribers.values
    subscribers = [:]
    last = nil
    for continuation in closing { continuation.finish() }
    let pending = waiters
    waiters = []
    for waiter in pending { waiter.resume() }
  }

  /// Coalesces overlapping triggers so only one query runs at a time, then re-runs once if newer changes arrived.
  func refresh() async {
    if refreshing {
      dirty = true
      await withCheckedContinuation { waiters.append($0) }
      return
    }
    refreshing = true
    while true {
      dirty = false
      guard !subscribers.isEmpty else {
        last = nil
        break
      }
      let feed: Feed<S.Value>
      do {
        feed = .value(try await subscription.value(from: handler))
      } catch {
        feed = .unavailable(error)
      }
      if dirty {
        if subscribers.isEmpty {
          last = nil
          break
        }
        continue
      }
      if subscribers.isEmpty {
        if case .unavailable = feed {
          last = nil
        } else {
          last = feed
        }
        break
      }
      if feed != last {
        last = feed
        for continuation in subscribers.values { continuation.yield(feed) }
      }
      if !dirty { break }
    }
    refreshing = false
    let pending = waiters
    waiters = []
    for waiter in pending { waiter.resume() }
  }
}
