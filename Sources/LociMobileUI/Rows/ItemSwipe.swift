import LociModel
import SwiftUI

/// What sliding an item sideways does once it slides far enough: to the right it is ticked, or taken when the
/// companion only suggested it; to the left it is pinned, or unpinned.
enum ItemSwipe: Equatable {
  case tick
  case pin

  /// How far the item slides before letting go does anything.
  static let reach: CGFloat = 72

  /// What letting go at `offset` does; `nil` short of the reach either way.
  init?(offset: CGFloat) {
    if offset >= Self.reach {
      self = .tick
    } else if offset <= -Self.reach {
      self = .pin
    } else {
      return nil
    }
  }

  /// A swipe only ticks where the section has circles to tick.
  static func allowed(_ swipe: ItemSwipe, in section: PanelItems) -> Bool {
    swipe == .pin || section.checks
  }

  /// The edit that does it, leaving the item where it was in its section.
  func edit(on item: PanelItem, in section: PanelItems) -> PanelEdit {
    var changed = item
    switch self {
    case .tick where item.proposed: changed = item.taken
    case .tick: changed.done.toggle()
    case .pin: changed.pinned.toggle()
    }
    return .put(changed, section: section.id, at: section.items.firstIndex { $0.id == item.id })
  }
}

/// The items of a section in the order they show: pinned ones first, then the others, then the done ones.
enum ItemOrder {
  static func shown(_ items: [PanelItem]) -> [PanelItem] {
    let open = items.filter { !$0.done }
    return open.filter(\.pinned) + open.filter { !$0.pinned } + items.filter(\.done)
  }
}

/// Where a new item goes when the person writes one at a section's foot: at its end, as theirs.
struct NewItem {
  let section: PanelItems
  let id: String

  func edit(_ text: String) -> PanelEdit? {
    let words = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !words.isEmpty else { return nil }
    return .put(.yours(id: id, text: words), section: section.id, at: nil)
  }
}

/// How the phone names an item the person adds: by a fresh id, or a fixed one for a test or a snapshot.
struct ItemIDs: Sendable {
  let make: @Sendable () -> String

  static let random = ItemIDs { EntityID().description }
}

/// How the items of a panel start, for a snapshot: items slid partway, and sections with words typed at their
/// foot.
struct ItemsLook: Equatable {
  var slid: [String: CGFloat] = [:]
  var typed: [String: String] = [:]
}

extension EnvironmentValues {
  @Entry var itemIDs = ItemIDs.random
  @Entry var itemsLook = ItemsLook()
}
