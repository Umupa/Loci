import Foundation
import LociModel
import SwiftUI

/// Bounded in-memory LRU cache of `WatchSourceHistory` point series keyed by `(SourceKey, field, range)` and
/// tagged with the snapshot `fetched` timestamp so switching chart spans renders visited or snapshot-backed
/// spans immediately without redundant subscriptions or blank flashes.
@MainActor
final class SourceHistoryCache: Equatable {
  struct Key: Hashable {
    let source: SourceKey
    let field: SourceField
    let range: PanelRange
  }

  struct Entry: Equatable {
    let fetched: Timestamp?
    let points: [SourcePoint]
  }

  static let shared = SourceHistoryCache()

  private let capacity: Int
  private var entries: [Key: Entry] = [:]
  private var order: [Key] = []

  init(capacity: Int = 128) {
    self.capacity = max(capacity, 1)
  }

  /// Returns the cached entry for `key` if present and marks it as most recently used.
  func entry(for key: Key) -> Entry? {
    guard let hit = entries[key] else { return nil }
    touch(key)
    return hit
  }

  /// Returns cached points for `key` if present and marks the entry as most recently used.
  func points(for key: Key) -> [SourcePoint]? {
    entry(for: key)?.points
  }

  /// Stores `points` tagged with `fetched` for `key`, evicting the least recently used entry when over capacity.
  func store(_ points: [SourcePoint], fetched: Timestamp? = nil, for key: Key) {
    entries[key] = Entry(fetched: fetched, points: points)
    touch(key)
    while order.count > capacity {
      let evicted = order.removeFirst()
      entries.removeValue(forKey: evicted)
    }
  }

  /// Cuts snapshot-backed `raw` points to `key.range`, returning the cached slice when `fetched` matches.
  func cutPoints(_ raw: [SourcePoint], for key: Key, fetched: Timestamp?) -> [SourcePoint] {
    if let fetched, let hit = entries[key], hit.fetched == fetched {
      touch(key)
      return hit.points
    }
    let cut = SourceHistory.cut(raw, to: key.range)
    if let fetched {
      store(cut, fetched: fetched, for: key)
    }
    return cut
  }

  /// Removes all cached history series.
  func reset() {
    entries.removeAll()
    order.removeAll()
  }

  private func touch(_ key: Key) {
    if let index = order.firstIndex(of: key) {
      order.remove(at: index)
    }
    order.append(key)
  }

  nonisolated static func == (lhs: SourceHistoryCache, rhs: SourceHistoryCache) -> Bool {
    lhs === rhs
  }
}

extension EnvironmentValues {
  /// In-memory cache of chart history series across range switches.
  @Entry var sourceHistoryCache: SourceHistoryCache?
}
