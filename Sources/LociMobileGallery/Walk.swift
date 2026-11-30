import Foundation
import LociModel

/// The same made-up prices on every run: a seeded walk, so the gallery's pictures can be compared.
struct Walk: RandomNumberGenerator {
  private var state: UInt64

  init(seed: UInt64) {
    state = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
  }

  mutating func next() -> UInt64 {
    state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
    return state
  }

  /// `count` points ending now, `step` apart, drifting by `drift` each step.
  static func points(seed: UInt64, count: Int, from start: Double, drift: Double, swing: Double, step: TimeInterval)
    -> [SourcePoint]
  {
    var walk = Walk(seed: seed)
    var value = start
    let now = Date()
    return (0..<count).map { index in
      value += Double.random(in: -swing...swing, using: &walk) + drift
      return SourcePoint(at: Timestamp(now.addingTimeInterval(-Double(count - 1 - index) * step)), value: value)
    }
  }

  /// `count` daily candles ending today.
  static func candles(seed: UInt64, count: Int, from start: Double) -> [SourceCandle] {
    var walk = Walk(seed: seed)
    var close = start
    let now = Date()
    return (0..<count).map { index in
      let open = close
      close = open * (1 + Double.random(in: -0.022...0.024, using: &walk))
      let high = max(open, close) * (1 + Double.random(in: 0...0.01, using: &walk))
      let low = min(open, close) * (1 - Double.random(in: 0...0.01, using: &walk))
      return SourceCandle(
        at: Timestamp(now.addingTimeInterval(-Double(count - 1 - index) * 86_400)), open: open, high: high, low: low,
        close: close)
    }
  }
}

/// A time today, or `days` before, at `hour:minute`.
func today(_ hour: Int, _ minute: Int, daysAgo days: Int = 0) -> Timestamp {
  let calendar = Calendar.current
  let day = calendar.date(byAdding: .day, value: -days, to: Date()) ?? Date()
  return Timestamp(calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day) ?? day)
}

func field(_ text: String) -> SourceField? { SourceField(text) }
