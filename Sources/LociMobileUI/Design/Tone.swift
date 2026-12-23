import SwiftUI

/// A color with its own value in dark and in light; neither is the other inverted.
public struct Tone: ShapeStyle {
  public let dark: Color
  public let light: Color
  private let codes: (dark: UInt32, light: UInt32)?

  public init(dark: UInt32, light: UInt32, alpha: (dark: Double, light: Double) = (1, 1)) {
    self.dark = Color(hex: dark, opacity: alpha.dark)
    self.light = Color(hex: light, opacity: alpha.light)
    codes = (dark, light)
  }

  public init(dark: Color, light: Color) {
    self.dark = dark
    self.light = light
    codes = nil
  }

  /// `#RRGGBB` in dark or light, for a page drawn by a web view; `nil` for a tone made of colors.
  public func css(dark: Bool) -> String? {
    codes.map { String(format: "#%06X", dark ? $0.dark : $0.light) }
  }

  public func resolve(in environment: EnvironmentValues) -> Color {
    color(in: environment.colorScheme)
  }

  public func color(in scheme: ColorScheme) -> Color {
    scheme == .dark ? dark : light
  }
}

extension Color {
  public init(hex: UInt32, opacity: Double = 1) {
    self.init(
      .sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255,
      blue: Double(hex & 0xFF) / 255, opacity: opacity)
  }
}
