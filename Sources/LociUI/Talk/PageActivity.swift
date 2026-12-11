import SwiftUI

/// Per-page visibility and motion state observed only by leaf modifiers and animations, so switching pages
/// leaves kept `TalkScreen` subtrees untouched.
@MainActor
@Observable
final class PageActivity {
  var isFront: Bool
  var isOnScreen: Bool
  var isSliding: Bool

  init(isFront: Bool = true, isOnScreen: Bool = true, isSliding: Bool = false) {
    self.isFront = isFront
    self.isOnScreen = isOnScreen
    self.isSliding = isSliding
  }
}

/// Holds one stable `PageActivity` per `SlidePage` and mutates only the pages whose state actually changed.
@MainActor
final class PageActivityRegistry {
  private var entries: [SlidePage: PageActivity] = [:]

  func activity(for page: SlidePage) -> PageActivity {
    if let existing = entries[page] { return existing }
    let created = PageActivity(isFront: false, isOnScreen: false, isSliding: false)
    entries[page] = created
    return created
  }

  func update(front: SlidePage, onScreen: Set<SlidePage>, sliding: Bool, kept: Set<SlidePage>) {
    for page in kept.union(onScreen).union([front]) {
      let entry = activity(for: page)
      let nextFront = page == front
      let nextOnScreen = onScreen.contains(page)
      let nextSliding = sliding && nextOnScreen
      if entry.isFront != nextFront { entry.isFront = nextFront }
      if entry.isOnScreen != nextOnScreen { entry.isOnScreen = nextOnScreen }
      if entry.isSliding != nextSliding { entry.isSliding = nextSliding }
    }
    let alive = kept.union(onScreen).union([front])
    for key in Array(entries.keys) where !alive.contains(key) {
      entries.removeValue(forKey: key)
    }
  }
}

extension EnvironmentValues {
  /// Visibility and sliding state for the enclosing companion page; `nil` outside `SlidingPages`.
  @Entry var pageActivity: PageActivity?
}

/// Applies hit-testing and accessibility gating from a page's own `PageActivity` without changing the page's inputs.
struct PageGate: ViewModifier {
  let activity: PageActivity

  func body(content: Content) -> some View {
    content
      .allowsHitTesting(activity.isFront)
      .accessibilityHidden(!activity.isFront)
  }
}
