import Foundation

/// Where the thumb of a capsule of tabs sits as the pages under it move. `progress` is how many pages along the
/// pager is: whole on a page, a fraction while a finger drags or a page glides.
struct TabTrack: Equatable {
  let count: Int
  let width: CGFloat

  func offset(at progress: CGFloat) -> CGFloat {
    width * clamped(progress)
  }

  /// The tab of the page most on screen.
  func nearest(to progress: CGFloat) -> Int {
    Int(clamped(progress).rounded())
  }

  private func clamped(_ progress: CGFloat) -> CGFloat {
    min(max(progress, 0), CGFloat(max(count - 1, 0)))
  }
}

/// Which page is chosen as the pager scrolls: only the page a scroll comes to rest on, never the ones it glides
/// past on the way to a tab further off.
struct PageSettling<Page: Equatable>: Equatable {
  private(set) var selection: Page
  private var moving = false

  init(selection: Page) {
    self.selection = selection
  }

  /// The tab was chosen some other way, such as on the capsule.
  mutating func chose(_ page: Page) {
    selection = page
  }

  mutating func began() {
    moving = true
  }

  /// The page now at the front; the one to choose, if it is to be chosen now.
  mutating func passed(_ page: Page) -> Page? {
    guard !moving, page != selection else { return nil }
    selection = page
    return page
  }

  /// The scroll came to rest on `page`; the one to choose, if it is new.
  mutating func ended(at page: Page) -> Page? {
    moving = false
    guard page != selection else { return nil }
    selection = page
    return page
  }
}
