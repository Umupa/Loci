import SwiftUI

/// The warm colors of the phone: the Mac's tones, on the phone's own paper.
enum Ink {
  /// The page under everything.
  static let paper = Tone(dark: 0x121110, light: 0xF3F1EC)
  /// The page at the edges, where content fades under the bars.
  static let paperVeil = Tone(dark: 0x121110, light: 0xF3F1EC, alpha: (0.86, 0.86))
  /// A panel, a card.
  static let card = Tone(dark: 0x1E1C19, light: 0xFFFFFF)
  /// What sits inside a card: a cell, a list line.
  static let nest = Tone(dark: 0x282521, light: 0xF5F3EE)
  static let ink = Tone(dark: 0xF2EEE6, light: 0x1D1B18)
  static let inkMuted = Tone(dark: 0x9A968F, light: 0x6E6B66)
  /// Dates, codes and glyphs; never for words that must be read.
  static let inkFaint = Tone(dark: 0x5E5C59, light: 0xACAAA7)
  static let line = Tone(dark: 0xFFF5E6, light: 0x1D1B18, alpha: (0.08, 0.09))
  static let lineStrong = Tone(dark: 0xFFF5E6, light: 0x1D1B18, alpha: (0.13, 0.14))
  static let fill = Tone(dark: 0xFFF5E6, light: 0x1D1B18, alpha: (0.05, 0.045))
  static let fillStrong = Tone(dark: 0xFFF5E6, light: 0x1D1B18, alpha: (0.09, 0.08))
  /// Amber, for marks and controls; `accentInk` when amber is the color of words.
  static let accent = Tone(dark: 0xEBA53A, light: 0xD98E1F)
  static let accentInk = Tone(dark: 0xF3D9AE, light: 0x94590A)
  /// Words and glyphs on an amber face.
  static let onAccent = Tone(dark: 0x1A1206, light: 0x1A1206)
  /// Up in red, as markets in China write it.
  static let rise = Tone(dark: 0xF0675A, light: 0xD0453A)
  static let fall = Tone(dark: 0x3DBB7F, light: 0x23905E)
  static let bubble = Tone(dark: 0x211F1C, light: 0xFFFFFF)
  static let bubbleMine = Tone(dark: 0x2E2B27, light: 0xE9E6E0)
  /// Around the companion's bubble in light, where white would melt into the paper.
  static let bubbleEdge = Tone(dark: 0x000000, light: 0x000000, alpha: (0, 0.05))
  /// The thumb of the tab capsule and of a segmented control.
  static let thumb = Tone(dark: 0xF2EEE6, light: 0xFFFFFF)
  static let thumbInk = Tone(dark: 0x16130F, light: 0x1D1B18)
  static let segmentThumb = Tone(dark: 0x3A3631, light: 0xFFFFFF)
  /// The warm light in the corners of the page.
  static let glowTop = Tone(dark: 0xEBA53A, light: 0xD98E1F, alpha: (0.085, 0.10))
  static let glowBottom = Tone(dark: 0x786046, light: 0xAA9678, alpha: (0.12, 0.14))
  /// The brown a card's shadow is tinted.
  static let shadow = Tone(dark: 0x000000, light: 0x3C2A0E, alpha: (0.7, 0.35))
}
