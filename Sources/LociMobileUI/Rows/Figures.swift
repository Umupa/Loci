import LociGlance
import LociModel
import SwiftUI

/// How chart rows write numbers: digits grouped the same in either language, a dash for one not got yet,
/// changes signed with a true minus.
enum Figures {
  static let missing = "—"
  private static let locale = Locale(identifier: "en_US")

  static func number(_ value: Double?, style: PanelStyle, defaultDigits: Int = 2) -> String {
    guard let value, value.isFinite else { return missing }
    let digits = style.digits ?? defaultDigits
    let written =
      switch style.format {
      case .percent: plain(value * 100, digits: digits) + "%"
      case .number: plain(value, digits: digits)
      }
    return style.unit.map { "\(written) \($0)" } ?? written
  }

  /// `0.0118` is `+1.18%`, `-0.0186` is `−1.86%`.
  static func change(_ value: Double?, digits: Int = 2) -> String {
    guard let value, value.isFinite else { return missing }
    let rounded = (value * 100 * pow(10, Double(digits))).rounded() / pow(10, Double(digits))
    let sign = rounded > 0 ? "+" : rounded < 0 ? "−" : ""
    return sign + plain(abs(rounded), digits: digits) + "%"
  }

  static func plain(_ value: Double, digits: Int) -> String {
    value.formatted(.number.locale(locale).grouping(.automatic).precision(.fractionLength(digits)))
      .replacing("-", with: "−")
  }

  /// A zone's stop under its bar, with no digits it does not need: `0`, `3%`, `12.5%`.
  static func stop(_ value: Double, style: PanelStyle) -> String {
    guard value != 0 else { return "0" }
    let shown = style.format == .percent ? value * 100 : value
    let written = shown.formatted(
      .number.locale(locale).grouping(.automatic).precision(.fractionLength(0...(style.digits ?? 2)))
    ).replacing("-", with: "−")
    if style.format == .percent { return written + "%" }
    return style.unit.map { "\(written) \($0)" } ?? written
  }

  /// Red up, green down, ink for neither.
  static func tone(_ change: Double?) -> Tone {
    guard let change, change.isFinite, abs(change) >= 0.00005 else { return Ink.ink }
    return change > 0 ? Ink.rise : Ink.fall
  }

  /// The share of the way from `low` to `high` that `value` is, kept from 0 to 1.
  static func share(_ value: Double, from low: Double, to high: Double) -> Double {
    guard high > low else { return 0 }
    return min(max((value - low) / (high - low), 0), 1)
  }
}
