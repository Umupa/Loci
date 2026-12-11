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

/// Tracks which tabs have been visited or dragged into view so unvisited tabs stay unmounted until needed and
/// visited tabs stay alive without tearing down state or subscriptions.
struct VisitedTabs<Tab: Hashable>: Equatable {
  private(set) var mounted: Set<Tab>

  init() {
    mounted = []
  }

  init(initial: Tab) {
    mounted = [initial]
  }

  func isMounted(_ tab: Tab, current: Tab) -> Bool {
    tab == current || mounted.contains(tab)
  }

  @discardableResult
  mutating func visit(_ tab: Tab) -> Bool {
    mounted.insert(tab).inserted
  }

  /// Whether any tab overlapping a horizontal pager's scroll `progress` is not yet mounted.
  func needsReveal(around progress: CGFloat, in tabs: [Tab]) -> Bool {
    guard !tabs.isEmpty else { return false }
    let clamped = min(max(progress, 0), CGFloat(tabs.count - 1))
    let lower = Int(floor(clamped))
    let upper = Int(ceil(clamped))
    if tabs.indices.contains(lower), !mounted.contains(tabs[lower]) { return true }
    if upper != lower, tabs.indices.contains(upper), !mounted.contains(tabs[upper]) { return true }
    return false
  }

  /// Mounts the tabs overlapping a horizontal pager's scroll `progress` during an interactive drag.
  mutating func reveal(around progress: CGFloat, in tabs: [Tab]) {
    guard !tabs.isEmpty else { return }
    let clamped = min(max(progress, 0), CGFloat(tabs.count - 1))
    let lower = Int(floor(clamped))
    let upper = Int(ceil(clamped))
    if tabs.indices.contains(lower) { mounted.insert(tabs[lower]) }
    if tabs.indices.contains(upper) { mounted.insert(tabs[upper]) }
  }
}

/// Tracks visited page indices inside a paged panel card, keeping visited pages mounted across switches and
/// dropping indices that no longer exist if the panel shrinks.
struct VisitedPages: Equatable {
  private(set) var mounted: Set<Int>

  init(initial: Int = 0) {
    mounted = [max(initial, 0)]
  }

  func activeIndex(chosen: Int, count: Int) -> Int {
    min(max(chosen, 0), max(count - 1, 0))
  }

  func isMounted(_ index: Int, active: Int) -> Bool {
    index == active || mounted.contains(index)
  }

  mutating func visit(_ index: Int, count: Int) {
    guard count > 0 else { return }
    mounted = mounted.filter { $0 < count }
    mounted.insert(activeIndex(chosen: index, count: count))
  }

  mutating func reconcile(chosen: Int, count: Int) {
    guard count > 0 else {
      mounted = []
      return
    }
    mounted = mounted.filter { $0 < count }
    mounted.insert(activeIndex(chosen: chosen, count: count))
  }
}

/// The three tabs shown in the left pane of a wide window; 「聊天」 stays beside them and maps to 「首页」.
enum BesideTab: CaseIterable, Hashable {
  case home, library, projects

  init(_ tab: MobileTab) {
    switch tab {
    case .projects: self = .projects
    case .library: self = .library
    case .home, .chat: self = .home
    }
  }
}
