import LociModel
import SwiftUI

/// The bars over a reading page and how far into it the reader is. The page opens on its text alone; a tap in the
/// middle brings the bars and any tap puts them away, as does moving on. On a book, a tap on either side turns the
/// page while the bars are away.
@MainActor
@Observable
final class ReaderChrome {
  private(set) var shown = false
  /// How far through the article or the book the page is.
  var share = 0.0
  @ObservationIgnored private var liveShare = 0.0

  /// What a tap at `x` across a page `width` wide does: shows or hides the bars, or, on a page that `turns`,
  /// returns the way to turn it.
  func tap(at x: CGFloat, in width: CGFloat, turns: Bool) -> Int {
    if shown {
      shown = false
      return 0
    }
    let step = x > width * 2 / 3 ? 1 : x < width / 3 ? -1 : 0
    guard turns, step != 0 else {
      syncShare()
      shown = true
      return 0
    }
    return step
  }

  func show() {
    syncShare()
    shown = true
  }

  func moved() {
    if shown { shown = false }
  }

  /// Tracks continuous scroll progress without writing observed state while the bars are hidden.
  func track(_ next: Double) {
    let clamped = min(max(next, 0), 1)
    liveShare = clamped
    if shown { share = clamped }
  }

  /// Publishes the latest tracked scroll share when scrolling settles or bars appear.
  func syncShare() {
    if share != liveShare { share = liveShare }
  }
}

extension BookContents {
  /// The table of contents' entry for the chapter being read: the last one that starts at or before it.
  func entry(reading chapter: Int) -> Int? {
    toc.lastIndex { $0.chapter <= chapter }
  }

  /// The title of the part of the book a share of it falls in.
  func title(at share: Fraction) -> String? {
    guard let place = place(of: share), let index = entry(reading: place.chapter) else { return nil }
    return toc[index].title
  }
}

/// How a reading page first shows: its text alone, or, for looking at it, with its bars, its contents or Aa open.
public enum ReaderStart: Sendable {
  case text, bars, contents, look
}

extension EnvironmentValues {
  @Entry var readerStart = ReaderStart.text
}

extension View {
  /// Opens every reading page under this view as `start` says.
  public func readerStart(_ start: ReaderStart) -> some View {
    environment(\.readerStart, start)
  }
}
