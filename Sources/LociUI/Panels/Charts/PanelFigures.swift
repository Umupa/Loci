import Foundation
import LociModel
import SwiftUI

/// The snapshots chart rows read their numbers from, and the home whose sources they are.
struct PanelData: Equatable {
  var readings = PanelReadings()
  var home = Home.chat

  func number(_ number: PanelNumber) -> Double? { readings.number(number, of: home) }
  func number(_ number: PanelNumber?) -> Double? { number.flatMap { readings.number($0, of: home) } }
  func text(_ text: PanelText?) -> String? { text.flatMap { readings.text($0, of: home) } }
  func value(_ field: SourceField) -> SourceValue? { readings.value(field, of: home) }
  func key(_ field: SourceField) -> SourceKey { SourceKey(home, field.source) }
}

extension EnvironmentValues {
  @Entry var panelData = PanelData()
}

/// How chart rows write numbers: digits grouped the same in either language, a dash for one not got yet,
/// changes signed with a true minus.
enum PanelFigures {
  static let missing = "—"
  private static let locale = Locale(identifier: "en_US")
  private static let powers: [Double] = [1, 10, 100, 1_000, 10_000, 100_000, 1_000_000]
  private static let divisors: [UInt64] = [1, 10, 100, 1_000, 10_000, 100_000, 1_000_000]
  private static let trueMinusBytes: [UInt8] = [0xE2, 0x88, 0x92]

  static func number(_ value: Double?, style: PanelStyle, defaultDigits: Int = 2) -> String {
    guard let value, value.isFinite else { return missing }
    let digits = style.digits ?? defaultDigits
    let written: String
    switch style.format {
    case .percent:
      written = plain(value * 100, digits: digits) + "%"
    case .number:
      written = plain(value, digits: digits)
    }
    return style.unit.map { "\(written) \($0)" } ?? written
  }

  /// `0.0118` is `+1.18%`, `-0.0186` is `−1.86%`.
  static func change(_ value: Double?, digits: Int = 2) -> String {
    guard let value, value.isFinite else { return missing }
    let clamped = max(0, digits)
    if clamped < powers.count {
      let magnitude = abs(value * 100) * powers[clamped]
      if magnitude < 4.5e15 {
        let scaled = UInt64(magnitude.rounded())
        let prefix: [UInt8] =
          if scaled == 0 {
            []
          } else if value > 0 {
            [0x2B]
          } else {
            trueMinusBytes
          }
        return formatFixed(
          scaled: scaled, digits: clamped, grouped: true, stripTrailingZeros: false, prefix: prefix, suffix: [0x25])
      }
    }
    let scale = pow(10, Double(clamped))
    let rounded = (value * 100 * scale).rounded() / scale
    let sign = rounded > 0 ? "+" : rounded < 0 ? "−" : ""
    return sign + plain(abs(rounded), digits: clamped) + "%"
  }

  static func plain(_ value: Double, digits: Int) -> String {
    let clamped = max(0, digits)
    if value.isFinite, clamped < powers.count {
      let magnitude = abs(value) * powers[clamped]
      if magnitude < 4.5e15 {
        let scaled = UInt64(magnitude.rounded(.toNearestOrEven))
        let prefix = value < 0 && scaled > 0 ? trueMinusBytes : []
        return formatFixed(
          scaled: scaled, digits: clamped, grouped: true, stripTrailingZeros: false, prefix: prefix, suffix: [])
      }
    }
    let written = value.formatted(
      .number.locale(locale).grouping(.automatic).precision(.fractionLength(clamped)))
    return written.replacing("-", with: "−")
  }

  /// Formats a numeric text field without grouping, matching `PanelReadings.text(_:of:)`.
  static func plainUnformatted(_ value: Double) -> String {
    guard value.isFinite else { return value.formatted(.number.grouping(.never)) }
    if value.rounded(.towardZero) == value, abs(value) < 9e15 {
      return String(Int64(value))
    }
    let magnitude = abs(value) * powers[6]
    if magnitude < 4.5e15 {
      let scaled = UInt64(magnitude.rounded(.toNearestOrEven))
      let prefix: [UInt8] = value < 0 && scaled > 0 ? [0x2D] : []
      return formatFixed(
        scaled: scaled, digits: 6, grouped: false, stripTrailingZeros: true, prefix: prefix, suffix: [])
    }
    return value.formatted(.number.grouping(.never))
  }

  /// A zone's stop under its bar, with no digits it does not need: `0`, `3%`, `12.5%`.
  static func stop(_ value: Double, style: PanelStyle) -> String {
    guard value != 0 else { return "0" }
    let digits = max(0, style.digits ?? 2)
    let shown = style.format == .percent ? value * 100 : value
    let written: String
    if shown.isFinite, digits < powers.count {
      let magnitude = abs(shown) * powers[digits]
      if magnitude < 4.5e15 {
        let scaled = UInt64(magnitude.rounded(.toNearestOrEven))
        let prefix = shown < 0 && scaled > 0 ? trueMinusBytes : []
        written = formatFixed(
          scaled: scaled, digits: digits, grouped: true, stripTrailingZeros: true, prefix: prefix, suffix: [])
      } else {
        written = shown.formatted(.number.locale(locale).grouping(.automatic).precision(.fractionLength(0...digits)))
          .replacing("-", with: "−")
      }
    } else {
      written = shown.formatted(.number.locale(locale).grouping(.automatic).precision(.fractionLength(0...digits)))
        .replacing("-", with: "−")
    }
    if style.format == .percent { return written + "%" }
    return style.unit.map { "\(written) \($0)" } ?? written
  }

  /// The block a change is written on: red up, green down, soft in the dark.
  static func block(_ change: Double?) -> Color {
    guard let change, change.isFinite, abs(change) >= 0.00005 else { return Palette.fill }
    return change > 0 ? Palette.riseBlock : Palette.fallBlock
  }

  /// Red for up, green for down, ink for neither.
  static func tone(_ change: Double?) -> Color {
    guard let change, change.isFinite, abs(change) >= 0.00005 else { return Palette.ink }
    return change > 0 ? Palette.rise : Palette.fall
  }

  private static func formatFixed(
    scaled: UInt64, digits: Int, grouped: Bool, stripTrailingZeros: Bool, prefix: [UInt8], suffix: [UInt8]
  ) -> String {
    let divisor = divisors[digits]
    let intPart = scaled / divisor
    var fracPart = scaled % divisor
    var fracDigits = digits
    if stripTrailingZeros {
      while fracDigits > 0, fracPart % 10 == 0 {
        fracPart /= 10
        fracDigits -= 1
      }
    }
    var intReversed: [UInt8] = []
    intReversed.reserveCapacity(24)
    if intPart == 0 {
      intReversed.append(0x30)
    } else {
      var remaining = intPart
      var groupCount = 0
      while remaining > 0 {
        if grouped, groupCount == 3 {
          intReversed.append(0x2C)
          groupCount = 0
        }
        intReversed.append(UInt8(0x30 + remaining % 10))
        remaining /= 10
        groupCount += 1
      }
    }
    var bytes: [UInt8] = []
    bytes.reserveCapacity(prefix.count + intReversed.count + (fracDigits > 0 ? fracDigits + 1 : 0) + suffix.count)
    bytes.append(contentsOf: prefix)
    for byte in intReversed.reversed() {
      bytes.append(byte)
    }
    if fracDigits > 0 {
      bytes.append(0x2E)
      var fracReversed: [UInt8] = []
      fracReversed.reserveCapacity(fracDigits)
      var remaining = fracPart
      for _ in 0..<fracDigits {
        fracReversed.append(UInt8(0x30 + remaining % 10))
        remaining /= 10
      }
      for byte in fracReversed.reversed() {
        bytes.append(byte)
      }
    }
    bytes.append(contentsOf: suffix)
    return String(decoding: bytes, as: UTF8.self)
  }
}

/// The share of the way from `low` to `high` that `value` is, kept from 0 to 1.
func panelShare(_ value: Double, from low: Double, to high: Double) -> Double {
  guard high > low else { return 0 }
  return min(max((value - low) / (high - low), 0), 1)
}
