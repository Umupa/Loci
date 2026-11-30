import SwiftUI

/// The warm colors of the phone: the Mac's tones, on the phone's own paper. The one source of them for the app's
/// interface, its widgets and its live activities.
public enum Ink {
  /// The page under everything.
  public static let paper = Tone(dark: 0x121110, light: 0xF3F1EC)
  /// The page at the edges, where content fades under the bars.
  public static let paperVeil = Tone(dark: 0x121110, light: 0xF3F1EC, alpha: (0.86, 0.86))
  /// A panel, a card.
  public static let card = Tone(dark: 0x1E1C19, light: 0xFFFFFF)
  /// What sits inside a card: a cell, a list line.
  public static let nest = Tone(dark: 0x282521, light: 0xF5F3EE)
  public static let ink = Tone(dark: 0xF2EEE6, light: 0x1D1B18)
  public static let inkMuted = Tone(dark: 0x9A968F, light: 0x6E6B66)
  /// Dates, codes and glyphs; never for words that must be read.
  public static let inkFaint = Tone(dark: 0x5E5C59, light: 0xACAAA7)
  public static let line = Tone(dark: 0xFFF5E6, light: 0x1D1B18, alpha: (0.08, 0.09))
  public static let lineStrong = Tone(dark: 0xFFF5E6, light: 0x1D1B18, alpha: (0.13, 0.14))
  public static let fill = Tone(dark: 0xFFF5E6, light: 0x1D1B18, alpha: (0.05, 0.045))
  public static let fillStrong = Tone(dark: 0xFFF5E6, light: 0x1D1B18, alpha: (0.09, 0.08))
  /// Amber, for marks and controls; `accentInk` when amber is the color of words.
  public static let accent = Tone(dark: 0xEBA53A, light: 0xD98E1F)
  public static let accentInk = Tone(dark: 0xF3D9AE, light: 0x94590A)
  /// Words and glyphs on an amber face.
  public static let onAccent = Tone(dark: 0x1A1206, light: 0x1A1206)
  /// Up in red, as markets in China write it.
  public static let rise = Tone(dark: 0xF0675A, light: 0xD0453A)
  public static let fall = Tone(dark: 0x3DBB7F, light: 0x23905E)
  public static let bubble = Tone(dark: 0x211F1C, light: 0xFFFFFF)
  public static let bubbleMine = Tone(dark: 0x2E2B27, light: 0xE9E6E0)
  /// Around the companion's bubble in light, where white would melt into the paper.
  public static let bubbleEdge = Tone(dark: 0x000000, light: 0x000000, alpha: (0, 0.05))
  /// The thumb of the tab capsule and of a segmented control.
  public static let thumb = Tone(dark: 0xF2EEE6, light: 0xFFFFFF)
  public static let thumbInk = Tone(dark: 0x16130F, light: 0x1D1B18)
  public static let segmentThumb = Tone(dark: 0x3A3631, light: 0xFFFFFF)
  /// The warm light in the corners of the page.
  public static let glowTop = Tone(dark: 0xEBA53A, light: 0xD98E1F, alpha: (0.085, 0.10))
  public static let glowBottom = Tone(dark: 0x786046, light: 0xAA9678, alpha: (0.12, 0.14))
  /// The brown a card's shadow is tinted.
  public static let shadow = Tone(dark: 0x000000, light: 0x3C2A0E, alpha: (0.7, 0.35))
  /// The words of code, by what they are; the Mac's code tones.
  public static let codeKeyword = Tone(dark: 0xE09A6A, light: 0x9C4524)
  public static let codeString = Tone(dark: 0xA9C27C, light: 0x4F6A22)
  public static let codeNumber = Tone(dark: 0xDDB86E, light: 0x7E5600)
  public static let codeName = Tone(dark: 0x93B9CC, light: 0x2C5F78)
  /// Behind words the person highlighted.
  public static let highlight = Tone(dark: 0xEBA53A, light: 0xF0B54A, alpha: (0.32, 0.38))
}
