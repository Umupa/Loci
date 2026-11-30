import SwiftUI

/// The phone's warm colours for the widgets and live activities, which cannot use the app's interface module.
/// The values are those of `Ink` in LociMobileUI.
public enum GlanceInk {
  public static let paper = GlanceTone(dark: 0x121110, light: 0xF3F1EC)
  public static let card = GlanceTone(dark: 0x1E1C19, light: 0xFFFFFF)
  public static let ink = GlanceTone(dark: 0xF2EEE6, light: 0x1D1B18)
  public static let inkMuted = GlanceTone(dark: 0x9A968F, light: 0x6E6B66)
  public static let inkFaint = GlanceTone(dark: 0x5E5C59, light: 0xACAAA7)
  public static let line = GlanceTone(dark: 0xFFF5E6, light: 0x1D1B18, alpha: (0.08, 0.09))
  public static let accent = GlanceTone(dark: 0xEBA53A, light: 0xD98E1F)
  public static let accentInk = GlanceTone(dark: 0xF3D9AE, light: 0x94590A)
  public static let onAccent = GlanceTone(dark: 0x1A1206, light: 0x1A1206)
}

/// A colour with its own value in dark and in light.
public struct GlanceTone: ShapeStyle {
  let dark: Color
  let light: Color

  init(dark: UInt32, light: UInt32, alpha: (dark: Double, light: Double) = (1, 1)) {
    self.dark = Self.color(dark, opacity: alpha.dark)
    self.light = Self.color(light, opacity: alpha.light)
  }

  public func resolve(in environment: EnvironmentValues) -> Color {
    environment.colorScheme == .dark ? dark : light
  }

  static func color(_ hex: UInt32, opacity: Double) -> Color {
    Color(
      .sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255,
      blue: Double(hex & 0xFF) / 255, opacity: opacity)
  }
}
