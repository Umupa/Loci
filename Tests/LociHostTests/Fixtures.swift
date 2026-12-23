import Foundation
import LociMedia
import LociModel
import LociStore
import Synchronization
import Testing

@testable import LociHost

/// Identifiers in a fixed sequence, a clock that moves only when told, and ticks that come only when sent.
final class TestWorld: Sendable {
  private let created: Mutex<UInt64>
  private let clock = Mutex<Timestamp>(TestWorld.instant)
  private let ticking = Mutex<[AsyncStream<Void>.Continuation]>([])
  /// 2025-11-17 08:00:00.123 in Shanghai, a Monday morning.
  static let instant = Timestamp(millisecondsSince1970: 1_763_337_600_123)
  static let timeZone = TimeZone(identifier: "Asia/Shanghai") ?? .gmt
  /// What the model services' requests reach, with keys kept in memory; none when `nil`.
  let models: (any Network)?
  /// What reading follows finds; nothing can be read when `nil`.
  let follows: (any FollowReading)?

  init(idOffset: UInt64 = 0, models: (any Network)? = nil, follows: (any FollowReading)? = nil) {
    self.follows = follows
    created = Mutex(idOffset)
    self.models = models
  }

  var environment: HostEnvironment {
    HostEnvironment(
      newID: { [self] in self.nextID() }, now: { [self] in self.now },
      discard: .permanently, ticks: { [self] in self.listen() }, media: .disconnected(follows: follows),
      modelKeys: models.map { _ in MemoryModelKeys() },
      modelClient: models.map { ModelClient(network: $0) } ?? ModelClient())
  }

  private func listen() -> AsyncStream<Void> {
    let (stream, continuation) = AsyncStream.makeStream(of: Void.self)
    ticking.withLock { $0.append(continuation) }
    return stream
  }

  var now: Timestamp { clock.withLock { $0 } }

  func set(to instant: Timestamp) {
    clock.withLock { $0 = instant }
  }

  func advance(minutes: Int64) {
    clock.withLock { $0 = Timestamp(millisecondsSince1970: $0.millisecondsSince1970 + minutes * 60_000) }
  }

  /// What the app's clock does once a minute.
  func tick() {
    for listener in ticking.withLock({ $0 }) { listener.yield() }
  }

  func nextID() -> EntityID {
    let seed = created.withLock { count in
      count += 1
      return count
    }
    var entropy = SeededGenerator(seed: seed)
    return EntityID(at: Date(timeIntervalSince1970: 1_763_337_600 + Double(seed)), entropy: &entropy)
  }
}

/// A temporary Loci folder and database location, deleted afterwards.
struct Place {
  let root: URL
  var database: URL { root.appending(path: "loci.sqlite") }
  var store: Store { Store(root: root, discard: .permanently) }

  init(root: URL = FileManager.default.temporaryDirectory.appending(path: "loci-host-\(UUID().uuidString)")) {
    self.root = root
  }

  func remove() {
    try? FileManager.default.removeItem(at: root)
  }

  /// Rewrites a file the way the Finder would, without going through the host.
  func edit(_ url: URL, _ change: (String) -> String) throws {
    try Data(change(try String(contentsOf: url, encoding: .utf8)).utf8).write(to: url)
  }
}

/// Runs `body` against a host started in a new temporary place, then closes it and deletes the place.
func withHost(
  models: (any Network)? = nil, follows: (any FollowReading)? = nil,
  _ body: (LocalHost, Place, TestWorld) async throws -> Void
) async throws {
  let place = Place()
  defer { place.remove() }
  let world = TestWorld(models: models, follows: follows)
  let host = try await LocalHost.start(root: place.root, database: place.database, environment: world.environment)
  do {
    try await body(host, place, world)
  } catch {
    await host.close()
    throw error
  }
  await host.close()
}

/// How long a test waits for what the host will do before it gives up. Every host test runs at the same time,
/// and on a runner with three cores the whole run can take longer than a few seconds, so a wait that short
/// fails because the machine is busy rather than because the host is wrong. Nothing a host test waits for is on
/// a timer, since ticks come only when the test sends them; this only stops a test that would wait forever.
let patience: Duration = .seconds(60)

/// The first value the feed delivers that satisfies `match`, or `nil` after `timeout`.
func first<Value: Sendable>(
  _ feed: AsyncStream<Feed<Value>>, within timeout: Duration = patience,
  where match: @escaping @Sendable (Feed<Value>) -> Bool
) async -> Feed<Value>? {
  await withTaskGroup(of: Feed<Value>?.self) { group in
    group.addTask {
      for await delivered in feed where match(delivered) { return delivered }
      return nil
    }
    group.addTask {
      try? await Task.sleep(for: timeout)
      return nil
    }
    let found = await group.next() ?? nil
    group.cancelAll()
    return found
  }
}

func value<Value: Sendable>(
  _ feed: AsyncStream<Feed<Value>>, within timeout: Duration = patience,
  where match: @escaping @Sendable (Value) -> Bool
) async -> Value? {
  let found = await first(feed, within: timeout) { delivered in
    if case .value(let value) = delivered { return match(value) }
    return false
  }
  guard case .value(let value) = found else { return nil }
  return value
}

struct SeededGenerator: RandomNumberGenerator {
  private var state: UInt64

  init(seed: UInt64) { state = seed }

  mutating func next() -> UInt64 {
    state &+= 0x9E37_79B9_7F4A_7C15
    var mixed = state
    mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9
    mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
    return mixed ^ (mixed >> 31)
  }
}

enum Fixture {
  /// An article to read and mark.
  static let schedulingText = "# 调度\n\n调度器先排除不合适的节点，再给剩下的节点打分。\n"
}
