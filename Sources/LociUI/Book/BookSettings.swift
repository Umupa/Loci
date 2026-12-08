import AppKit
import LociReaderKit
import SwiftUI

/// How books are set: size, line spacing, face and whether pages turn or scroll. One setting for every book, kept in the app's preferences.
struct BookSettings: Hashable {
  var size: Int
  var spacing: Spacing
  var face: Face
  var flow: BookFlow

  static let sizes = 14...28
  static let standard = BookSettings(size: 18, spacing: .normal, face: .serif, flow: .auto)

  enum Spacing: String, CaseIterable {
    case tight, normal, loose

    var lineHeight: Double {
      switch self {
      case .tight: 1.6
      case .normal: 1.85
      case .loose: 2.1
      }
    }

    var name: LocalizedStringResource {
      switch self {
      case .tight: .loci("book.spacingTight")
      case .normal: .loci("book.spacingNormal")
      case .loose: .loci("book.spacingLoose")
      }
    }
  }

  enum Face: String, CaseIterable {
    case serif, sans

    var family: String {
      switch self {
      case .serif: #"ui-serif, "Songti SC", serif"#
      case .sans: #"system-ui, "PingFang SC", sans-serif"#
      }
    }

    var name: LocalizedStringResource {
      switch self {
      case .serif: .loci("book.faceSerif")
      case .sans: .loci("book.faceSans")
      }
    }
  }

  static let sizeKey = "bookSize"
  static let spacingKey = "bookSpacing"
  static let faceKey = "bookFace"
  static let flowKey = "bookFlow"
}

extension BookFlow {
  var name: LocalizedStringResource {
    switch self {
    case .auto: .loci("book.flowAuto")
    case .onePage: .loci("book.flowOnePage")
    case .scroll: .loci("book.flowScroll")
    }
  }
}

/// Everything that decides where the lines of a book fall on its pages.
struct BookLayout: Hashable {
  var settings: BookSettings
  var dark: Bool
  var width: Double

  /// The page as the shared reader sets it, in the Mac's colors.
  var style: BookPageStyle {
    BookPageStyle(
      paint: BookPageStyle.Paint(
        paper: Self.hex(Tones.canvas, dark: dark), ink: Self.hex(Tones.ink, dark: dark),
        muted: Self.hex(Tones.inkMuted, dark: dark), well: Self.hex(Tones.well, dark: dark), dark: dark),
      face: settings.face.family, size: settings.size, lineHeight: settings.spacing.lineHeight, width: width,
      flow: settings.flow)
  }

  static func hex(_ color: NSColor, dark: Bool) -> String {
    var hex = "#000000"
    NSAppearance(named: dark ? .darkAqua : .aqua)?.performAsCurrentDrawingAppearance {
      guard let rgb = color.usingColorSpace(.sRGB) else { return }
      let parts = [rgb.redComponent, rgb.greenComponent, rgb.blueComponent].map { Int(($0 * 255).rounded()) }
      hex = "#" + parts.map { String(format: "%02X", $0) }.joined()
    }
    return hex
  }
}
