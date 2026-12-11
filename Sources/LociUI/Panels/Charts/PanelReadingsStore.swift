import Foundation
import LociModel
import SwiftUI

/// Per-source observable snapshot slot with derived caches for sorted candles and sparklines.
/// Only views that read a given `SourceKey`'s slot re-evaluate when that source updates.
@MainActor
@Observable
final class ReadingSlot {
  /// Pre-sorted, capped candles and their price extrema derived from one `SourceSnapshot`.
  struct CachedCandles: Equatable {
    static let empty = CachedCandles(candles: [], low: nil, high: nil)
    let candles: [SourceCandle]
    let low: Double?
    let high: Double?
  }

  var snapshot: SourceSnapshot?
  @ObservationIgnored private var cachedCandles: [SourceField: CachedCandles] = [:]
  @ObservationIgnored private var cachedSparks: [SourceField: [SourcePoint]] = [:]

  init(snapshot: SourceSnapshot? = nil) {
    self.snapshot = snapshot
  }

  /// Replaces the stored snapshot and clears derived caches only when `next` differs.
  func update(_ next: SourceSnapshot?) {
    guard snapshot != next else { return }
    cachedCandles.removeAll(keepingCapacity: true)
    cachedSparks.removeAll(keepingCapacity: true)
    snapshot = next
  }

  /// Returns cached sorted candles (capped to `SourceHistory.mostCandles`) for `field`.
  func candles(for field: SourceField) -> CachedCandles {
    guard let current = snapshot else { return .empty }
    if let hit = cachedCandles[field] { return hit }
    guard case .candles(let all) = current.value(field) else {
      cachedCandles[field] = .empty
      return .empty
    }
    let result = Self.prepareCandles(all)
    cachedCandles[field] = result
    return result
  }

  /// Returns cached sparkline points cut to the latest day (at most 60 points) for `field`.
  func spark(for field: SourceField) -> [SourcePoint] {
    guard let current = snapshot else { return [] }
    if let hit = cachedSparks[field] { return hit }
    guard case .points(let points) = current.value(field) else {
      cachedSparks[field] = []
      return []
    }
    let cut = SourceHistory.cut(points, to: .day, most: 60)
    cachedSparks[field] = cut
    return cut
  }

  /// Sorts candles only if out of order, slices to `SourceHistory.mostCandles`, and computes extrema in one pass.
  static func prepareCandles(_ all: [SourceCandle]) -> CachedCandles {
    guard !all.isEmpty else { return .empty }
    var sorted = true
    for index in 1..<all.count where all[index].at < all[index - 1].at {
      sorted = false
      break
    }
    let ordered = sorted ? all : all.sorted { $0.at < $1.at }
    let shown = ordered.count > SourceHistory.mostCandles ? Array(ordered.suffix(SourceHistory.mostCandles)) : ordered
    var low = shown[0].low
    var high = shown[0].high
    for candle in shown.dropFirst() {
      if candle.low < low { low = candle.low }
      if candle.high > high { high = candle.high }
    }
    return CachedCandles(candles: shown, low: low, high: high)
  }
}

/// Non-observable container of per-`SourceKey` observable `ReadingSlot`s so updating one data source
/// invalidates only the panel rows and time marks bound to that exact source.
@MainActor
final class PanelReadingsStore: Equatable {
  private var slots: [SourceKey: ReadingSlot] = [:]
  private var latest: [SourceKey: SourceSnapshot] = [:]

  /// Updates only the slots whose `SourceSnapshot` changed or disappeared.
  func update(with readings: PanelReadings) {
    let incoming = readings.snapshots
    latest = incoming
    for (key, snapshot) in incoming {
      let entry = slot(for: key)
      entry.update(snapshot)
    }
    for (key, entry) in slots where incoming[key] == nil {
      entry.update(nil)
    }
  }

  /// Returns the stable observable slot for `key`, creating one if needed.
  func slot(for key: SourceKey) -> ReadingSlot {
    if let existing = slots[key] { return existing }
    let created = ReadingSlot(snapshot: latest[key])
    slots[key] = created
    return created
  }

  func value(_ field: SourceField, of home: Home) -> SourceValue? {
    slot(for: SourceKey(home, field.source)).snapshot?.value(field)
  }

  func number(_ number: PanelNumber, of home: Home) -> Double? {
    switch number {
    case .fixed(let value): value
    case .field(let field): value(field, of: home)?.number
    }
  }

  func number(_ number: PanelNumber?, of home: Home) -> Double? {
    number.flatMap { self.number($0, of: home) }
  }

  func text(_ text: PanelText?, of home: Home) -> String? {
    guard let text else { return nil }
    switch text {
    case .fixed(let words): return words
    case .field(let field):
      switch value(field, of: home) {
      case .text(let words): return words
      case .number(let number): return PanelFigures.plainUnformatted(number)
      case .points, .candles, nil: return nil
      }
    }
  }

  func candles(_ field: SourceField, of home: Home) -> ReadingSlot.CachedCandles {
    slot(for: SourceKey(home, field.source)).candles(for: field)
  }

  func spark(_ field: SourceField, of home: Home) -> [SourcePoint] {
    slot(for: SourceKey(home, field.source)).spark(for: field)
  }

  /// Returns the fetch timestamp of `key`, observing only that source's slot.
  func fetched(of key: SourceKey) -> Timestamp? {
    slot(for: key).snapshot?.fetched
  }

  /// Computes the oldest fetch timestamp and staleness across `sources`, observing only those slots.
  func time(of sources: Set<SourceKey>) -> PanelDataTime? {
    guard !sources.isEmpty else { return nil }
    var oldest: Timestamp?
    var stale = false
    for key in sources {
      guard let snapshot = slot(for: key).snapshot else { continue }
      if let current = oldest {
        if snapshot.fetched < current { oldest = snapshot.fetched }
      } else {
        oldest = snapshot.fetched
      }
      if snapshot.isStale { stale = true }
    }
    return oldest.map { PanelDataTime(fetched: $0, stale: stale) }
  }

  nonisolated static func == (lhs: PanelReadingsStore, rhs: PanelReadingsStore) -> Bool {
    lhs === rhs
  }
}

/// Reads panel source values from the per-key `PanelReadingsStore` when available, falling back to static
/// `PanelData` injected by snapshots and previews.
@MainActor
struct PanelDataAccess {
  let store: PanelReadingsStore?
  let home: Home
  let fallback: PanelData

  var activeHome: Home { store != nil ? home : fallback.home }

  func key(_ field: SourceField) -> SourceKey {
    SourceKey(activeHome, field.source)
  }

  func number(_ number: PanelNumber) -> Double? {
    store?.number(number, of: home) ?? fallback.number(number)
  }

  func number(_ number: PanelNumber?) -> Double? {
    store?.number(number, of: home) ?? fallback.number(number)
  }

  func text(_ text: PanelText?) -> String? {
    store?.text(text, of: home) ?? fallback.text(text)
  }

  func value(_ field: SourceField) -> SourceValue? {
    store?.value(field, of: home) ?? fallback.value(field)
  }

  func candles(_ field: SourceField) -> ReadingSlot.CachedCandles {
    if let store { return store.candles(field, of: home) }
    guard case .candles(let all) = fallback.value(field) else { return .empty }
    return ReadingSlot.prepareCandles(all)
  }

  func spark(_ field: SourceField) -> [SourcePoint] {
    if let store { return store.spark(field, of: home) }
    guard case .points(let points) = fallback.value(field) else { return [] }
    return SourceHistory.cut(points, to: .day, most: 60)
  }

  func fetched(of key: SourceKey) -> Timestamp? {
    if let store { return store.fetched(of: key) }
    return fallback.readings.snapshots[key]?.fetched
  }
}

extension EnvironmentValues {
  /// Per-source observable store injected by `TalkScreen`.
  @Entry var panelReadingsStore: PanelReadingsStore?
  /// The home whose sources chart rows look up inside `panelReadingsStore`.
  @Entry var panelReadingsHome: Home = .chat
}
