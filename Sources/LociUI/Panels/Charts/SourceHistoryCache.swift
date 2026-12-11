import Foundation
import LociModel
import SwiftUI

/// Per-view observable sink notified when `SourceHistoryCache` delivers points for a watched chart span.
@MainActor
@Observable
final class HistorySink {
  private(set) var key: SourceHistoryCache.Key?
  private(set) var points: [SourcePoint]?

  func deliver(key: SourceHistoryCache.Key, points: [SourcePoint]) {
    if self.key == key, self.points == points { return }
    self.key = key
    self.points = points
  }
}

/// Bounded in-memory LRU cache and in-flight stream manager for `WatchSourceHistory` point series keyed by
/// `(SourceKey, field, range)` and tagged with snapshot `fetched` timestamp. Keeps rapid span switches from
/// cancelling first-value cache fills while preserving live remote streaming for the active span.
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

  private struct WeakSink {
    weak var value: HistorySink?
  }

  private struct ActiveStream {
    let token: UUID
    let requestedFetched: Timestamp?
    var receivedFirst: Bool
    var task: Task<Void, Never>
    var consumers: [ObjectIdentifier: WeakSink]
  }

  static let shared = SourceHistoryCache()

  private let capacity: Int
  private var entries: [Key: Entry] = [:]
  private var order: [Key] = []
  private var streams: [Key: ActiveStream] = [:]
  private var consumerKeys: [ObjectIdentifier: Key] = [:]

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

  /// Whether `sink` is currently attached to an active stream for `key`.
  func isWatching(_ sink: HistorySink, key: Key) -> Bool {
    consumerKeys[ObjectIdentifier(sink)] == key && streams[key] != nil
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

  /// Attaches `sink` to a deduplicated `WatchSourceHistory` stream for `key`, letting any previous unpopulated
  /// stream finish its first cache write before closing.
  func attach(
    _ sink: HistorySink, to key: Key, fetched: Timestamp?, host: any LociModel.Host,
    currentFetched: @escaping @MainActor () -> Timestamp?
  ) {
    let sinkID = ObjectIdentifier(sink)
    if let previous = consumerKeys[sinkID], previous != key {
      detach(sink, allowBackgroundFill: true)
    }
    if var existing = streams[key], existing.requestedFetched == fetched {
      existing.consumers[sinkID] = WeakSink(value: sink)
      streams[key] = existing
      consumerKeys[sinkID] = key
      if let hit = entries[key] {
        sink.deliver(key: key, points: hit.points)
      }
      return
    }
    if let stale = streams.removeValue(forKey: key) {
      stale.task.cancel()
    }
    let token = UUID()
    let task = Task { [weak self] in
      let subscription = WatchSourceHistory(key.source, field: key.field, range: key.range)
      for await value in host.subscribe(subscription) {
        guard !Task.isCancelled, let self else { break }
        guard case .value(.points(let incoming)?) = value else {
          if self.shouldStopDetachedStream(for: key, token: token) {
            break
          }
          continue
        }
        let liveFetched = currentFetched()
        if self.handleDelivery(incoming, fetched: liveFetched, for: key, token: token) {
          break
        }
      }
      self?.finishStream(for: key, token: token)
    }
    streams[key] = ActiveStream(
      token: token, requestedFetched: fetched, receivedFirst: false, task: task,
      consumers: [sinkID: WeakSink(value: sink)])
    consumerKeys[sinkID] = key
  }

  /// Detaches `sink` from its active stream. When `allowBackgroundFill` is true and no first value has landed yet,
  /// the stream finishes its initial cache fill before cancelling.
  func detach(_ sink: HistorySink, allowBackgroundFill: Bool) {
    let sinkID = ObjectIdentifier(sink)
    guard let key = consumerKeys.removeValue(forKey: sinkID), var stream = streams[key] else { return }
    stream.consumers.removeValue(forKey: sinkID)
    pruneDeadConsumers(&stream)
    if stream.consumers.isEmpty, stream.receivedFirst || !allowBackgroundFill {
      streams.removeValue(forKey: key)
      stream.task.cancel()
    } else {
      streams[key] = stream
    }
  }

  /// Removes all cached history series and cancels all active streams.
  func reset() {
    for stream in streams.values {
      stream.task.cancel()
    }
    streams.removeAll()
    consumerKeys.removeAll()
    entries.removeAll()
    order.removeAll()
  }

  private func handleDelivery(
    _ incoming: [SourcePoint], fetched: Timestamp?, for key: Key, token: UUID
  ) -> Bool {
    store(incoming, fetched: fetched, for: key)
    guard var stream = streams[key], stream.token == token else { return true }
    stream.receivedFirst = true
    pruneDeadConsumers(&stream)
    let activeSinks = stream.consumers.values.compactMap(\.value)
    streams[key] = stream
    for sink in activeSinks {
      sink.deliver(key: key, points: incoming)
    }
    return activeSinks.isEmpty
  }

  private func shouldStopDetachedStream(for key: Key, token: UUID) -> Bool {
    guard var stream = streams[key], stream.token == token else { return true }
    pruneDeadConsumers(&stream)
    streams[key] = stream
    return stream.consumers.isEmpty
  }

  private func finishStream(for key: Key, token: UUID) {
    guard let stream = streams[key], stream.token == token else { return }
    streams.removeValue(forKey: key)
    for sinkID in stream.consumers.keys where consumerKeys[sinkID] == key {
      consumerKeys.removeValue(forKey: sinkID)
    }
  }

  private func pruneDeadConsumers(_ stream: inout ActiveStream) {
    for (id, weakSink) in stream.consumers where weakSink.value == nil {
      stream.consumers.removeValue(forKey: id)
      consumerKeys.removeValue(forKey: id)
    }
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
