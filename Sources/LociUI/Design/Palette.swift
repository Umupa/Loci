import AppKit
import LociModel
import SwiftUI

/// The warm colors. Each one has its own value in dark and in light; neither is the other inverted.
///
/// Text colors are checked against the backgrounds they sit on, so every pair stays readable.
enum Palette {
  /// The content area.
  static let canvas = Color(nsColor: Tones.canvas)
  /// The panel beside the text, and code blocks.
  static let well = Color(nsColor: Tones.well)
  /// The window itself: under the sidebar, and around the cards the pages sit on.
  static let shell = Color(nsColor: Tones.shell)
  /// Cards and input fields.
  static let surface = Color(nsColor: Tones.surface)
  /// Under what is lifted while it is dragged.
  static let liftShadow = Color(nsColor: NSColor(dark: 0x000000, light: 0x3C2A0E, alpha: (dark: 0.55, light: 0.22)))
  static let ink = Color(nsColor: Tones.ink)
  static let inkMuted = Color(nsColor: Tones.inkMuted)
  /// Section labels, dates and glyphs; never for text that must be read.
  static let inkFaint = Color(nsColor: Tones.inkFaint)
  /// Hairlines between things and around cards.
  static let line = Color(nsColor: Tones.line)
  /// Hairlines that must show on a card, such as between rows of a group.
  static let lineStrong = Color(nsColor: Tones.lineStrong)
  /// Behind a row under the pointer.
  static let fill = Color(nsColor: Tones.fill)
  /// The track of a segmented control, and behind a button under the pointer.
  static let fillStrong = Color(nsColor: Tones.fillStrong)
  /// Behind text selected in the reader: a wash of ink, so it never reads as a highlight.
  static let selection = Color(nsColor: Tones.selection)
  /// A thing that is ready to use, such as an installed agent.
  static let ready = Color(nsColor: Tones.ready)
  /// The thumb of a segmented control and the face of a push button.
  static let thumb = Color(nsColor: Tones.thumb)
  /// The light ring around a small avatar, lifting it off whatever it sits on.
  static let ring = Color(nsColor: Tones.ring)
  /// Around a card in dark, where a shadow would not show.
  static let cardEdge = Color(nsColor: NSColor(rgb: 0xFFF5E6)).opacity(0.06)
  /// The brown a card's shadow is tinted, so it reads warm on the paper.
  static let warmShadow = Color(nsColor: NSColor(rgb: 0x281E0F))

  /// Behind a cover while it loads, and under a player.
  static let coverBackdrop = Color(nsColor: Tones.coverBackdrop)
  /// In a small thumbnail of an item that has no cover: paper in light, the backdrop in dark.
  static let coverPlaceholder = Color(nsColor: Tones.coverPlaceholder)
  /// Words over a cover or a picture, the same in light and dark because the picture is.
  static let onCover = Color(nsColor: NSColor(rgb: 0xFFF6EA))
  static let onCoverMuted = Color(nsColor: NSColor(rgb: 0xFFF0E0)).opacity(0.7)
  /// The dark wash a cover's title sits on.
  static let coverShade = Color(nsColor: NSColor(rgb: 0x0E0A07))
  /// The face of a menu or a sheet Loci draws itself: the color of `floating`, but solid, so nothing under it
  /// shows through the words.
  static let menuFace = Color(nsColor: Tones.menuFace)
  /// Over the window behind a sheet.
  static let scrim = Color(nsColor: Tones.scrim)
  /// Over the window behind a web page opened on it: dark enough that the page stands apart even where the
  /// blur under it is not drawn.
  static let pageScrim = Color(nsColor: Tones.pageScrim)
  /// Menus and bars that float over the page.
  static let floating = Color(nsColor: Tones.floating)

  /// Amber says one of three things, and every use names which, so amber anywhere else is plain to see: the one
  /// action a view asks for, work under way or media playing, and what is highlighted or chosen. Anything else is ink.
  enum Primary {
    /// The face of the one button a view asks you to press.
    static let fill = Color(nsColor: Tones.Primary.fill)
    /// Words and glyphs on that face.
    static let label = Color(nsColor: Tones.Primary.label)
  }

  /// Work under way and media playing: progress, the sentence or chapter playing, a stage running.
  enum Active {
    static let fill = Color(nsColor: Tones.Active.fill)
    /// Amber as the color of words, such as a percentage.
    static let text = Color(nsColor: Tones.Active.text)
    /// Behind what is playing: a wash, never a solid block.
    static let wash = Color(nsColor: Tones.Active.wash)
    /// A stage already done, on the stage ruler.
    static let line = Color(nsColor: Tones.Active.line)
    /// Words and glyphs on an amber fill.
    static let onFill = Color(nsColor: Tones.Primary.label)

    /// The light that flows around work under way, and around the window while Loci saves.
    enum Glow {
      static let amber = Color(nsColor: NSColor(rgb: 0xE9A23B))
      static let coral = Color(nsColor: NSColor(rgb: 0xFF7B5C))
      static let gold = Color(nsColor: NSColor(rgb: 0xFFD27A))
    }
  }

  /// What is highlighted or chosen: highlights, search hits, the option that is on, the field being typed in.
  enum Marked {
    static let fill = Color(nsColor: Tones.Marked.fill)
    static let text = Color(nsColor: Tones.Marked.text)
    /// Behind what is chosen: a wash, never a solid block.
    static let wash = Color(nsColor: Tones.Marked.wash)
    /// Around the field being typed in, or the thing chosen.
    static let line = Color(nsColor: Tones.Marked.line)
    /// Words and glyphs on an amber fill, such as a switch's or a checked box's.
    static let onFill = Color(nsColor: Tones.Primary.label)
    /// Under the words of a highlight.
    static let band = Color(nsColor: Tones.Marked.band)
    /// Over a passage or card just jumped to, fading out.
    static let flash = Color(nsColor: Tones.Marked.flash)
  }

  /// Work that failed.
  static let failure = Color(nsColor: Tones.failure)
  /// Paper and ink for the cover of an item without a picture.
  static let paper = Color(dark: 0x302B25, light: 0xF6F1E7)
  static let paperFoot = Color(dark: 0x27231E, light: 0xEDE5D6)
  static let paperInk = Color(dark: 0xF2E8D7, light: 0x2B2621)
  static let paperInkMuted = Color(dark: 0xB6A897, light: 0x6F6150)

  /// The colors sites mark themselves with, the same in light and dark as their marks are.
  enum Site {
    static let github = Color(nsColor: NSColor(rgb: 0x1F2328))
    static let hackerNews = Color(nsColor: NSColor(rgb: 0xFF6600))
    static let mark = Color(nsColor: NSColor(rgb: 0xFFFFFF))
  }

  /// Code, colored by what each word is. Code sits on `well`.
  enum Code {
    static let keyword = Color(nsColor: Tones.codeKeyword)
    static let string = Color(nsColor: Tones.codeString)
    static let number = Color(nsColor: Tones.codeNumber)
    static let name = Color(nsColor: Tones.codeName)
  }

  /// The pairs of text and background the interface uses, for checking contrast.
  static let readablePairs: [(text: Color, background: Color, name: String)] = [
    (ink, canvas, "ink on canvas"), (ink, surface, "ink on surface"),
    (ink, well, "ink on well"),
    (ink, shell, "ink on the window"), (inkMuted, shell, "muted on the window"),
    (ink, Marked.wash, "selected text"), (ink, Active.wash, "playing text"),
    (ink, selection, "text selected in the reader"), (ink, Marked.band, "highlighted text"),
    (ink, Color(nsColor: Tones.Marked.readerBand), "highlighted text in the reader"),
    (inkMuted, canvas, "muted on canvas"), (inkMuted, surface, "muted on surface"),
    (Active.text, canvas, "amber text on canvas"), (Active.text, surface, "amber text on surface"),
    (Marked.text, canvas, "chosen text on canvas"), (Primary.label, Primary.fill, "text on amber"),
    (paperInk, paper, "cover title on paper"), (paperInk, paperFoot, "cover title on paper foot"),
    (paperInkMuted, paper, "cover source on paper"), (paperInkMuted, paperFoot, "cover source on paper foot"),
    (Code.keyword, well, "code keyword"), (Code.string, well, "code string"),
    (Code.number, well, "code number"), (Code.name, well, "code name"),
  ]
}

/// The same colors for AppKit, which draws the reader's text.
enum Tones {
  /// See `Palette.Primary`.
  enum Primary {
    static let fill = Amber.solid
    static let label = NSColor(dark: 0x1A1206, light: 0x1A1206)
  }

  /// See `Palette.Active`.
  enum Active {
    static let fill = Amber.solid
    static let text = Amber.text
    static let wash = Amber.wash
    static let line = Amber.line
  }

  /// See `Palette.Marked`.
  enum Marked {
    static let fill = Amber.solid
    static let text = Amber.text
    static let wash = Amber.wash
    static let line = Amber.line
    static let band = NSColor(dark: 0xEBA53A, light: 0xD98E1F, alpha: (dark: 0.30, light: 0.26))
    /// A highlight in the reader, a little lighter in dark so long passages stay readable.
    static let readerBand = NSColor(dark: 0xF3BA65, light: 0xD98E1F, alpha: (dark: 0.30, light: 0.20))
    static let flash = NSColor(dark: 0xEBA53A, light: 0xD98E1F, alpha: (dark: 0.6, light: 0.6))
  }

  static let shell = NSColor(dark: 0x100F0E, light: 0xF4F2EE)
  static let canvas = NSColor(dark: 0x191816, light: 0xFEFDFB)
  static let well = NSColor(dark: 0x131211, light: 0xF7F5F1)
  static let surface = NSColor(dark: 0x22201E, light: 0xFFFFFF)
  static let ink = NSColor(dark: 0xF2EEE6, light: 0x1D1B18)
  static let inkMuted = NSColor(dark: 0x9C9891, light: 0x6B6863)
  static let inkFaint = NSColor(dark: 0x5E5C59, light: 0xACAAA7)
  static let line = NSColor(dark: 0xFFF5E6, light: 0x1D1B18, alpha: (dark: 0.08, light: 0.075))
  static let lineStrong = NSColor(dark: 0xFFF5E6, light: 0x1D1B18, alpha: (dark: 0.12, light: 0.12))
  static let fill = NSColor(dark: 0xFFF5E6, light: 0x1D1B18, alpha: (dark: 0.045, light: 0.04))
  static let fillStrong = NSColor(dark: 0xFFF5E6, light: 0x1D1B18, alpha: (dark: 0.085, light: 0.065))
  static let selection = NSColor(dark: 0xFFF5E6, light: 0x1D1B18, alpha: (dark: 0.16, light: 0.11))
  static let ready = NSColor(dark: 0x6CC783, light: 0x34A853)
  static let thumb = NSColor(dark: 0x3B3835, light: 0xFFFFFF)
  static let ring = NSColor(dark: 0xFFF5E6, light: 0xFFFFFF, alpha: (dark: 0.14, light: 0.9))
  static let coverBackdrop = NSColor(dark: 0x2A2420, light: 0x2A2420)
  static let failure = NSColor(dark: 0xEE7A60, light: 0xC9503A)
  static let coverPlaceholder = NSColor(dark: 0x2A2420, light: 0xEFEAE2)
  static let menuFace = NSColor(dark: 0x2C2824, light: 0xFDFBF8)
  static let scrim = NSColor(dark: 0x000000, light: 0x281C0C, alpha: (dark: 0.32, light: 0.10))
  static let pageScrim = NSColor(dark: 0x000000, light: 0x281C0C, alpha: (dark: 0.45, light: 0.22))
  static let floating = NSColor(dark: 0x2C2824, light: 0xFDFBF8, alpha: (dark: 0.96, light: 0.96))
  static let codeKeyword = NSColor(dark: 0xE09A6A, light: 0x9C4524)
  static let codeString = NSColor(dark: 0xA9C27C, light: 0x4F6A22)
  static let codeNumber = NSColor(dark: 0xDDB86E, light: 0x7E5600)
  static let codeName = NSColor(dark: 0x93B9CC, light: 0x2C5F78)
}

extension Color {
  init(dark: UInt32, light: UInt32) {
    self.init(nsColor: NSColor(dark: dark, light: light))
  }
}

extension NSColor {
  /// A color that follows the appearance it is drawn in, for text drawn by AppKit.
  convenience init(dark: UInt32, light: UInt32, alpha: (dark: CGFloat, light: CGFloat) = (1, 1)) {
    self.init(name: nil) { appearance in
      let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
      return NSColor(rgb: isDark ? dark : light).withAlphaComponent(isDark ? alpha.dark : alpha.light)
    }
  }
}

extension NSColor {
  convenience init(rgb: UInt32) {
    self.init(
      srgbRed: CGFloat((rgb >> 16) & 0xFF) / 255, green: CGFloat((rgb >> 8) & 0xFF) / 255,
      blue: CGFloat(rgb & 0xFF) / 255, alpha: 1)
  }
}

/// The amber itself, seen only through what it says: `Tones.Primary`, `Tones.Active` and `Tones.Marked`.
private enum Amber {
  static let solid = NSColor(dark: 0xEBA53A, light: 0xD98E1F)
  static let text = NSColor(dark: 0xF3D9AE, light: 0x94590A)
  static let wash = NSColor(dark: 0xEBA53A, light: 0xD98E1F, alpha: (dark: 0.17, light: 0.15))
  static let line = NSColor(dark: 0xEBA53A, light: 0xD98E1F, alpha: (dark: 0.6, light: 0.55))
}
