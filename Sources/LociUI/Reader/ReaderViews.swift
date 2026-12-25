import AppKit
import LociModel
import SwiftUI

/// Text to read in one column: opens at a quote, and says where the reader is as they scroll.
///
/// When the text changes while it is shown, the reader stays where it was.
struct Reader: NSViewRepresentable {
  let text: ReadingText
  /// Where to open the first time this text is shown.
  let start: TextQuote?
  var width = ReadingWidth.comfortable
  var marks: [ReaderMark] = []
  var searchMatches: [NSRange] = []
  var activeSearchIndex: Int?
  /// A passage to bring into view and flash; a new serial brings it again.
  var reveal: Reveal?
  /// Words to select as soon as they are shown, as if the reader had just chosen them; for a snapshot.
  var selected: String?
  let events: ReaderEvents
  let passageBar: PassagePopover

  func makeCoordinator() -> ReaderCoordinator {
    ReaderCoordinator(events: events, passageBar: passageBar)
  }

  func makeNSView(context: Context) -> NSScrollView {
    context.coordinator.makeScrollView()
  }

  func updateNSView(_ scrollView: NSScrollView, context: Context) {
    context.coordinator.events = events
    context.coordinator.locale = context.environment.locale
    context.coordinator.measure(width)
    context.coordinator.show(text, from: start)
    context.coordinator.mark(marks)
    context.coordinator.highlightSearch(searchMatches, active: activeSearchIndex)
    if let reveal { context.coordinator.reveal(reveal) }
    if let selected { context.coordinator.select(selected) }
  }
}

/// A request to show a passage of the reading text, in UTF-16 units.
struct Reveal: Equatable {
  let range: NSRange
  let serial: Int
  var original: NSRange?
}

/// What the reader tells the page around it.
struct ReaderEvents {
  /// The reader settled with this quote at the top of the window.
  var moved: (TextQuote) -> Void = { _ in }
  /// The end of the text has been on screen.
  var reachedEnd: () -> Void = {}
  /// How far down the text the reader has scrolled, from 0 at the top to 1 at the end.
  var scrolledThrough: (Double) -> Void = { _ in }
  var openLink: (URL) -> Void = { _ in }
  /// What a selected passage offers; `nil` offers nothing.
  var passage: PassageActions?
  var tablePassage: PassageActions?
  /// A highlight was chosen in the text, by clicking it or by highlighting a picture.
  var noteClicked: (EntityID) -> Void = { _ in }
  /// A picture was just highlighted from its tools, which leave no bar to write its thought in.
  var pictureHighlighted: (EntityID) -> Void = { _ in }
  /// A picture in the text was clicked to inspect at full size.
  var pictureOpened: (String) -> Void = { _ in }
}

/// The amber dot at the end of a highlight that has questions.
final class NoteDot: NSView {
  static let size: CGFloat = 4
  var clicked: () -> Void = {}

  override func draw(_ dirtyRect: NSRect) {
    Tones.Marked.fill.setFill()
    NSBezierPath(ovalIn: bounds).fill()
  }

  override func mouseDown(with event: NSEvent) {
    clicked()
  }

  override func resetCursorRects() {
    addCursorRect(bounds, cursor: .pointingHand)
  }
}

/// The scroll view's clip view, which says when the reader has scrolled.
final class ReaderClipView: NSClipView {
  var scrolled: () -> Void = {}
  private var lastReportedOrigin: NSPoint?

  override func setBoundsOrigin(_ newOrigin: NSPoint) {
    super.setBoundsOrigin(newOrigin)
    reportScroll()
  }

  /// Not every scroll goes through `setBoundsOrigin`; deduplicates when both fire for the same origin.
  override func scroll(to newOrigin: NSPoint) {
    super.scroll(to: newOrigin)
    reportScroll()
  }

  private func reportScroll() {
    let origin = bounds.origin
    guard lastReportedOrigin != origin else { return }
    lastReportedOrigin = origin
    scrolled()
  }
}

extension ReaderCoordinator {
  /// The words after a picture, standing in for it while the text shows its description instead.
  static func after(picture quote: TextQuote) -> TextQuote? {
    guard quote.text == "\u{FFFC}", let after = quote.after?.trimmingCharacters(in: .whitespacesAndNewlines) else {
      return nil
    }
    return try? TextQuote(after)
  }

  /// A few words at the start of the paragraph that starts nearest the top of the window, quoted with their
  /// context: reopening there puts the reader back within half a paragraph of where they were.
  ///
  /// The top is taken a margin below the window's edge, where opening at a quote puts its paragraph.
  func topQuote() -> TextQuote? {
    guard let textView, let scrollView else { return nil }
    textView.layOutViewport()
    let visible = scrollView.documentVisibleRect
    guard let current else { return nil }
    let point = CGPoint(x: 0, y: visible.minY + ReadingStyle.inset.height + 1)
    guard
      let offset =
        textView.originalTableOffset(at: point)
        ?? textView.nearestParagraph(at: point).map({ current.map.original(NSRange(location: $0, length: 0)).location })
    else { return nil }
    let plain = current.original
    let utf16 = plain as NSString
    let location = min(offset, utf16.length)
    let paragraph = utf16.paragraphRange(for: NSRange(location: location, length: 0))
    let words = utf16.substring(with: paragraph).trimmingCharacters(in: .newlines).prefix(Self.quoteLength)
    guard let start = Range(NSRange(location: location, length: 0), in: plain)?.lowerBound,
      let end = plain.index(start, offsetBy: words.count, limitedBy: plain.endIndex)
    else { return nil }
    return try? TextQuote(quoting: start..<end, in: plain)
  }
}
