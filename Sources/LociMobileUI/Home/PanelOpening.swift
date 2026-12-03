import LociModel

/// Which panels of a page are opened out in place, showing all of their rows and their charts taller; the rest
/// stay folded.
struct PanelOpening: Equatable {
  private(set) var open: Set<PanelPlace>

  init(open: Set<PanelPlace> = []) {
    self.open = open
  }

  func isOpen(_ place: PanelPlace) -> Bool {
    open.contains(place)
  }

  mutating func toggle(_ place: PanelPlace) {
    if open.contains(place) { open.remove(place) } else { open.insert(place) }
  }

  /// Whether opening out a panel of `body` shows more than its card: only charts grow.
  static func grows(_ body: PanelBody) -> Bool {
    switch body {
    case .rows(let rows): rows.contains(where: isChart)
    case .pages(let pages): pages.contains { $0.rows.contains(where: isChart) }
    }
  }

  private static func isChart(_ row: PanelRow) -> Bool {
    switch row {
    case .line, .candles, .heat: true
    default: false
    }
  }
}
