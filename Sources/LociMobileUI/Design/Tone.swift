import SwiftUI

/// A color with its own value in dark and in light; neither is the other inverted.
struct Tone: ShapeStyle {
  let dark: Color
  let light: Color

  init(dark: UInt32, light: UInt32, alpha: (dark: Double, light: Double) = (1, 1)) {
    self.dark = Color(hex: dark, opacity: alpha.dark)
    self.light = Color(hex: light, opacity: alpha.light)
  }

  init(dark: Color, light: Color) {
    self.dark = dark
    self.light = light
  }

  func resolve(in environment: EnvironmentValues) -> Color {
    color(in: environment.colorScheme)
  }

  func color(in scheme: ColorScheme) -> Color {
    scheme == .dark ? dark : light
  }
}

extension Color {
  init(hex: UInt32, opacity: Double = 1) {
    self.init(
      .sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255,
      blue: Double(hex & 0xFF) / 255, opacity: opacity)
  }
}
