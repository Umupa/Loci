import Foundation

/// What a line or a candle chart draws: a field's points over a span, or its candles.
public enum SourceHistory: Hashable, Codable, Sendable {
  case points([SourcePoint])
  case candles([SourceCandle])

  /// The most points a line is drawn with; a panel is never wider than this many.
  public static let mostPoints = 300
  /// The most candles a chart shows, the newest.
  public static let mostCandles = 60

  /// The points within `range` of the newest, thinned evenly to at most `most`, keeping the first and last.
  public static func cut(_ points: [SourcePoint], to range: PanelRange, most: Int = mostPoints) -> [SourcePoint] {
    guard !points.isEmpty else { return [] }
    let ordered = isAscending(points) ? points : points.sorted { $0.at < $1.at }
    guard let newest = ordered.last else { return [] }
    let start = newest.at.millisecondsSince1970 - range.milliseconds
    let first = lowerBound(in: ordered, startMilliseconds: start)
    return thinnedSlice(ordered[first...], to: most)
  }

  /// The newest `most` candles in ascending time order, avoiding a sort when already ordered.
  public static func newestCandles(_ candles: [SourceCandle], most: Int = mostCandles) -> [SourceCandle] {
    guard !candles.isEmpty else { return [] }
    let ordered = isAscending(candles) ? candles : candles.sorted { $0.at < $1.at }
    return Array(ordered.suffix(most))
  }

  /// Evenly spaced picks that keep the first and the last.
  public static func thinned<Element>(_ elements: [Element], to most: Int) -> [Element] {
    guard elements.count > most, most >= 2 else { return elements }
    let step = Double(elements.count - 1) / Double(most - 1)
    return (0..<most).map { elements[Int((Double($0) * step).rounded())] }
  }

  private static func thinnedSlice(_ slice: ArraySlice<SourcePoint>, to most: Int) -> [SourcePoint] {
    guard slice.count > most, most >= 2 else { return Array(slice) }
    let step = Double(slice.count - 1) / Double(most - 1)
    let base = slice.startIndex
    var result: [SourcePoint] = []
    result.reserveCapacity(most)
    for index in 0..<most {
      result.append(slice[base + Int((Double(index) * step).rounded())])
    }
    return result
  }

  private static func isAscending(_ points: [SourcePoint]) -> Bool {
    guard points.count > 1 else { return true }
    for index in 1..<points.count where points[index].at < points[index - 1].at {
      return false
    }
    return true
  }

  private static func isAscending(_ candles: [SourceCandle]) -> Bool {
    guard candles.count > 1 else { return true }
    for index in 1..<candles.count where candles[index].at < candles[index - 1].at {
      return false
    }
    return true
  }

  private static func lowerBound(in points: [SourcePoint], startMilliseconds start: Int64) -> Int {
    var low = 0
    var high = points.count
    while low < high {
      let mid = low + (high - low) / 2
      if points[mid].at.millisecondsSince1970 < start {
        low = mid + 1
      } else {
        high = mid
      }
    }
    return low
  }
}
