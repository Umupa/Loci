import Foundation
import LociModel
import Synchronization

/// Bounded in-memory cache of `source_snapshot` rows on one `StoreDatabase`, kept strictly linearizable with
/// writes via a generation counter so hot panel and project bar reads avoid repeated SQLite reads and JSON decodes.
final class SnapshotCache: Sendable {
  enum Lookup: Sendable {
    case miss
    case absent
    case hit(SourceSnapshot)
  }

  private enum Stored: Sendable {
    case absent
    case snapshot(SourceSnapshot)
  }

  private struct State: Sendable {
    var generation: UInt64 = 0
    var entries: [SourceKey: Stored] = [:]
    var order: [SourceKey] = []
  }

  private static let limit = 256
  private let state = Mutex(State())

  func generation() -> UInt64 {
    state.withLock { $0.generation }
  }

  func lookup(_ source: SourceKey) -> Lookup {
    state.withLock { state in
      guard let stored = state.entries[source] else { return .miss }
      switch stored {
      case .absent: return .absent
      case .snapshot(let snapshot): return .hit(snapshot)
      }
    }
  }

  func lookup(_ sources: Set<SourceKey>) -> (hits: [SourceKey: SourceSnapshot], misses: [SourceKey]) {
    state.withLock { state in
      var hits: [SourceKey: SourceSnapshot] = Dictionary(minimumCapacity: sources.count)
      var misses: [SourceKey] = []
      for source in sources {
        guard let stored = state.entries[source] else {
          misses.append(source)
          continue
        }
        if case .snapshot(let snapshot) = stored {
          hits[source] = snapshot
        }
      }
      return (hits, misses)
    }
  }

  func lookupFetched(_ sources: Set<SourceKey>) -> (hits: [SourceKey: Timestamp], misses: [SourceKey]) {
    state.withLock { state in
      var hits: [SourceKey: Timestamp] = Dictionary(minimumCapacity: sources.count)
      var misses: [SourceKey] = []
      for source in sources {
        guard let stored = state.entries[source] else {
          misses.append(source)
          continue
        }
        if case .snapshot(let snapshot) = stored {
          hits[source] = snapshot.fetched
        }
      }
      return (hits, misses)
    }
  }

  func storeRead(_ fetched: [SourceKey: SourceSnapshot], requested: [SourceKey], ifGeneration expected: UInt64) {
    state.withLock { state in
      guard state.generation == expected else { return }
      for source in requested {
        let value: Stored = fetched[source].map(Stored.snapshot) ?? .absent
        Self.insert(value, for: source, into: &state)
      }
    }
  }

  func recordWrite(_ snapshot: SourceSnapshot, for source: SourceKey) {
    state.withLock { state in
      state.generation &+= 1
      Self.insert(.snapshot(snapshot), for: source, into: &state)
    }
  }

  func invalidate(_ source: SourceKey) {
    state.withLock { state in
      state.generation &+= 1
      state.entries.removeValue(forKey: source)
      if let index = state.order.firstIndex(of: source) { state.order.remove(at: index) }
    }
  }

  func invalidateProject(_ project: Project.ID) {
    let target = Home.project(project)
    state.withLock { state in
      state.generation &+= 1
      let removed = state.entries.keys.filter { $0.home == target }
      for key in removed { state.entries.removeValue(forKey: key) }
      state.order.removeAll { $0.home == target }
    }
  }

  private static func insert(_ value: Stored, for key: SourceKey, into state: inout State) {
    if state.entries[key] != nil, let index = state.order.firstIndex(of: key) {
      state.order.remove(at: index)
    }
    state.entries[key] = value
    state.order.append(key)
    while state.order.count > limit {
      let oldest = state.order.removeFirst()
      state.entries.removeValue(forKey: oldest)
    }
  }
}
