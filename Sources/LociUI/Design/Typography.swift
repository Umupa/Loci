import AppKit
import SwiftUI

/// The type scale. Interface and reading text are the system sans-serif; titles a reader dwells on and quoted
/// words are the system serif (New York, and Songti for Chinese). macOS has no dynamic type sizes, so sizes
/// are fixed points.
enum Typography {
  /// The name at the top of an item's page and of a settings page.
  static let title = Font.system(size: 20, weight: .bold)
  /// The name of the page in its top bar.
  static let pageTitle = Font.system(size: 16, weight: .semibold)
  static let body = Font.system(size: 13)
  static let bodyEmphasis = Font.system(size: 13, weight: .medium)
  /// Above a group of rows in the sidebar.
  static let sectionLabel = Font.system(size: 11, weight: .semibold)
  /// The words of a segmented control or a chip.
  static let control = Font.system(size: 12, weight: .medium)
  static let caption = Font.system(size: 11)
  /// Paths, versions and addresses.
  static let mono = Font.system(size: 11).monospaced()
  /// Times, dates and lengths: the interface's own face with figures of one width.
  static let figures = Font.system(size: 11.5).monospacedDigit()

  /// Words quoted from the text, in a message or a card.
  static let quote = Serif.Face(size: 13)
  /// The words of a highlight on its card.
  static let highlightQuote = Serif.Face(size: 14)

  /// A card's title in the gallery.
  static let cardTitle = Font.system(size: 13, weight: .medium)
  /// The title under a video still being prepared.
  static let preparingTitle = Serif.Face(size: 26, weight: .semibold)
  /// The title of an episode on its page.
  static let episodeTitle = Serif.Face(size: 18, weight: .semibold)
  /// The title under a player.
  static let mediaTitle = Serif.Face(size: 22, weight: .semibold)
  /// A chapter's name between the sentences of a transcript.
  static let chapterTitle = Serif.Face(size: 15.5, weight: .semibold)
  /// A sentence of a transcript, and its translation under it.
  static let transcript = Font.system(size: 14)
  static let transcriptTranslation = Font.system(size: 13)
  /// A paragraph of talk on an episode's page.
  static let episodeTranscript = Font.system(size: 15)
  /// The clock under a player.
  static let clock = Font.system(size: 11.5).monospacedDigit()
  /// A small button's words.
  static let button = Font.system(size: 12.5, weight: .medium)
  static let buttonStrong = Font.system(size: 13, weight: .semibold)
  static let buttonLarge = Font.system(size: 13.5, weight: .semibold)

  /// Plain text of items.
  static let reading = Font.system(size: readingSize)
  static let readingSize: CGFloat = 16
  static let readingWidth: CGFloat = 564
}

extension NSFont {
  /// The system serif, as `Font.Design.serif` is in SwiftUI.
  static func serif(ofSize size: CGFloat, weight: NSFont.Weight = .regular) -> NSFont {
    let system = NSFont.systemFont(ofSize: size, weight: weight)
    return system.fontDescriptor.withDesign(.serif).flatMap { NSFont(descriptor: $0, size: size) } ?? system
  }
}
