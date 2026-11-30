import SwiftUI

/// Sans for what is read, the serif for big titles, monospaced digits for numbers.
enum Typeface {
  static let body = Font.system(size: 17)
  static let bubble = Font.system(size: 17)
  static let panelTitle = Font.system(size: 17, weight: .semibold)
  static let label = Font.system(size: 15, weight: .semibold)
  static let line = Font.system(size: 16, weight: .medium)
  static let small = Font.system(size: 14)
  static let tab = Font.system(size: 17, weight: .medium)
  static let segment = Font.system(size: 15, weight: .medium)
  static let pageTitle = Font.system(size: 34, weight: .bold, design: .serif)
  static let figure = Font.system(size: 30, weight: .semibold).monospacedDigit()
  static let mono = Font.system(size: 15, weight: .medium, design: .monospaced)
  static let monoSmall = Font.system(size: 12, design: .monospaced)
  static let monoTiny = Font.system(size: 11, design: .monospaced)
}
