import Foundation

/// The snapshots of the sources a panel column's rows point at, by source. What turns a row's fields into
/// numbers on screen, here and on another Mac alike.
public struct PanelReadings: Hashable, Codable, Sendable {
  public let snapshots: [SourceKey: SourceSnapshot]

  public init(_ snapshots: [SourceKey: SourceSnapshot] = [:]) {
    self.snapshots = snapshots
  }

  public func value(_ field: SourceField, of home: Home) -> SourceValue? {
    snapshots[SourceKey(home, field.source)]?.value(field)
  }

  /// `nil` when the source has not been fetched yet or has no such number.
  public func number(_ number: PanelNumber, of home: Home) -> Double? {
    switch number {
    case .fixed(let value): value
    case .field(let field): value(field, of: home)?.number
    }
  }

  /// A number field is written as it is, so a date given as `20261123` still shows.
  public func text(_ text: PanelText, of home: Home) -> String? {
    switch text {
    case .fixed(let words): return words
    case .field(let field):
      switch value(field, of: home) {
      case .text(let words): return words
      case .number(let number): return number.formatted(.number.grouping(.never))
      case .points, .candles, nil: return nil
      }
    }
  }

  /// When the panel's numbers were got: the oldest of its sources, stale when any of them is.
  public func time(of panel: Panel, in home: Home) -> PanelDataTime? {
    let found = panel.sources(of: home).compactMap { snapshots[$0] }
    guard let oldest = found.map(\.fetched).min() else { return nil }
    return PanelDataTime(fetched: oldest, stale: found.contains(where: \.isStale))
  }

  /// Projects raw snapshots down to only the sources and fields the given panels draw, trimming sparklines
  /// and candles to render limits while dropping script state, breakage metadata, and line history series
  /// fetched on demand via `WatchSourceHistory`.
  public static func projected(
    for panels: [(home: Home, panel: Panel)], from snapshots: [SourceKey: SourceSnapshot]
  ) -> PanelReadings {
    guard !snapshots.isEmpty, !panels.isEmpty else { return PanelReadings() }
    var needs: [SourceKey: SourceProjectionNeed] = [:]
    for (home, panel) in panels {
      panel.collectProjectionNeeds(in: home, into: &needs)
    }
    var slim: [SourceKey: SourceSnapshot] = Dictionary(minimumCapacity: needs.count)
    for (source, need) in needs {
      guard let snapshot = snapshots[source] else { continue }
      var records: [String: SourceRecord] = [:]
      for (recordName, fieldNeeds) in need.records {
        guard let record = snapshot.records[recordName] else { continue }
        var kept: SourceRecord = Dictionary(minimumCapacity: fieldNeeds.count)
        for (fieldName, shape) in fieldNeeds {
          guard let value = record[fieldName] else { continue }
          switch shape {
          case .raw:
            kept[fieldName] = value
          case .spark:
            if case .points(let points) = value {
              kept[fieldName] = .points(SourceHistory.cut(points, to: .day, most: 60))
            } else {
              kept[fieldName] = value
            }
          case .candles:
            if case .candles(let candles) = value {
              kept[fieldName] = .candles(SourceHistory.newestCandles(candles))
            } else {
              kept[fieldName] = value
            }
          }
        }
        if !kept.isEmpty { records[recordName] = kept }
      }
      slim[source] = SourceSnapshot(
        fetched: snapshot.fetched, tried: snapshot.tried, failures: snapshot.failures, records: records)
    }
    return PanelReadings(slim)
  }
}

private enum ProjectedFieldShape {
  case raw
  case spark
  case candles
}

private struct SourceProjectionNeed {
  var records: [String: [String: ProjectedFieldShape]] = [:]

  mutating func add(_ field: SourceField, as shape: ProjectedFieldShape) {
    var fields = records[field.record] ?? [:]
    if let existing = fields[field.field] {
      if existing != shape { fields[field.field] = .raw }
    } else {
      fields[field.field] = shape
    }
    records[field.record] = fields
  }
}

/// The time written right of a panel's title, and whether a source behind it failed its last try.
public struct PanelDataTime: Hashable, Sendable {
  public let fetched: Timestamp
  public let stale: Bool

  public init(fetched: Timestamp, stale: Bool) {
    self.fetched = fetched
    self.stale = stale
  }
}

extension Panel {
  /// Every source the panel's rows point at.
  public func sources(of home: Home) -> Set<SourceKey> {
    var result: Set<SourceKey> = []
    switch body {
    case .rows(let rows):
      for row in rows { row.collectSources(in: home, into: &result) }
    case .pages(let pages):
      for page in pages {
        for row in page.rows { row.collectSources(in: home, into: &result) }
      }
    }
    return result
  }

  /// Every field the panel's rows point at.
  public var fields: [SourceField] {
    let rows =
      switch body {
      case .rows(let rows): rows
      case .pages(let pages): pages.flatMap(\.rows)
      }
    return rows.flatMap(\.fields)
  }

  fileprivate func collectProjectionNeeds(in home: Home, into needs: inout [SourceKey: SourceProjectionNeed]) {
    let rows =
      switch body {
      case .rows(let rows): rows
      case .pages(let pages): pages.flatMap(\.rows)
      }
    for row in rows {
      row.collectProjectionNeeds(in: home, into: &needs)
    }
  }
}

extension PanelRow {
  var fields: [SourceField] {
    switch self {
    case .quotes(let quotes):
      return quotes.flatMap { quote in
        [quote.price.field, quote.change?.field, quote.spark, quote.asOf?.field].compactMap { $0 }
      }
    case .line(let chart):
      return [chart.value.field, chart.change?.field].compactMap { $0 }
        + chart.ranges.values.sorted { "\($0)" < "\($1)" }
    case .ruler(let ruler):
      return [ruler.value, ruler.share, ruler.low, ruler.high].compactMap(\.field)
    case .allocation(let allocation):
      return [allocation.total?.field, allocation.change?.field].compactMap { $0 }
        + allocation.slices.flatMap { [$0.actual.field, $0.target?.field].compactMap { $0 } }
    case .heat(let tiles):
      return tiles.flatMap { [$0.weight.field, $0.change.field].compactMap { $0 } }
    case .candles(let candles):
      return [candles.series] + candles.lines.compactMap(\.price.field)
    case .zones(let zones):
      return zones.rows.compactMap(\.value.field)
    case .sentence, .cells, .label, .list, .prominent, .bars, .picture, .items:
      return []
    }
  }

  fileprivate func collectSources(in home: Home, into sources: inout Set<SourceKey>) {
    func insert(_ field: SourceField?) {
      guard let field else { return }
      sources.insert(SourceKey(home, field.source))
    }
    switch self {
    case .quotes(let quotes):
      for quote in quotes {
        insert(quote.price.field)
        insert(quote.change?.field)
        insert(quote.spark)
        insert(quote.asOf?.field)
      }
    case .line(let chart):
      insert(chart.value.field)
      insert(chart.change?.field)
      for field in chart.ranges.values { insert(field) }
    case .ruler(let ruler):
      insert(ruler.value.field)
      insert(ruler.share.field)
      insert(ruler.low.field)
      insert(ruler.high.field)
    case .allocation(let allocation):
      insert(allocation.total?.field)
      insert(allocation.change?.field)
      for slice in allocation.slices {
        insert(slice.actual.field)
        insert(slice.target?.field)
      }
    case .heat(let tiles):
      for tile in tiles {
        insert(tile.weight.field)
        insert(tile.change.field)
      }
    case .candles(let candles):
      insert(candles.series)
      for line in candles.lines { insert(line.price.field) }
    case .zones(let zones):
      for row in zones.rows { insert(row.value.field) }
    case .sentence, .cells, .label, .list, .prominent, .bars, .picture, .items:
      break
    }
  }

  fileprivate func collectProjectionNeeds(in home: Home, into needs: inout [SourceKey: SourceProjectionNeed]) {
    func needRaw(_ field: SourceField?) {
      guard let field else { return }
      needs[SourceKey(home, field.source), default: SourceProjectionNeed()].add(field, as: .raw)
    }
    func needTimeOnly(_ field: SourceField) {
      let key = SourceKey(home, field.source)
      if needs[key] == nil { needs[key] = SourceProjectionNeed() }
    }
    switch self {
    case .quotes(let quotes):
      for quote in quotes {
        needRaw(quote.price.field)
        needRaw(quote.change?.field)
        needRaw(quote.asOf?.field)
        if let spark = quote.spark {
          needs[SourceKey(home, spark.source), default: SourceProjectionNeed()].add(spark, as: .spark)
        }
      }
    case .line(let chart):
      needRaw(chart.value.field)
      needRaw(chart.change?.field)
      for field in chart.ranges.values {
        needTimeOnly(field)
      }
    case .ruler(let ruler):
      needRaw(ruler.value.field)
      needRaw(ruler.share.field)
      needRaw(ruler.low.field)
      needRaw(ruler.high.field)
    case .allocation(let allocation):
      needRaw(allocation.total?.field)
      needRaw(allocation.change?.field)
      for slice in allocation.slices {
        needRaw(slice.actual.field)
        needRaw(slice.target?.field)
      }
    case .heat(let tiles):
      for tile in tiles {
        needRaw(tile.weight.field)
        needRaw(tile.change.field)
      }
    case .candles(let candles):
      needs[SourceKey(home, candles.series.source), default: SourceProjectionNeed()].add(candles.series, as: .candles)
      for line in candles.lines {
        needRaw(line.price.field)
      }
    case .zones(let zones):
      for row in zones.rows {
        needRaw(row.value.field)
      }
    case .sentence, .cells, .label, .list, .prominent, .bars, .picture, .items:
      break
    }
  }
}

extension PanelText {
  public var field: SourceField? {
    if case .field(let field) = self { field } else { nil }
  }
}
