import SwiftUI

/// How the interface is laid out in a window of a given width. Only the width counts, never the device or its
/// size class, as an iPad's windows can be dragged to any width.
struct MobileLayout: Equatable {
  enum Kind: Equatable {
    /// The phone's three pages, swiped between.
    case phone
    /// The panels in one column with the conversation beside them.
    case beside
    /// The panels in two columns with the conversation beside them.
    case wide
  }

  let kind: Kind
  /// The width of the panels' side, its margins included.
  let panels: CGFloat
  /// The width of the conversation's side, its margins included.
  let talk: CGFloat

  /// From this width the conversation moves beside the panels.
  static let besideFrom: CGFloat = 720
  /// From this width the panels take two columns.
  static let wideFrom: CGFloat = 1180

  init(width: CGFloat) {
    if width < Self.besideFrom {
      kind = .phone
      panels = width
      talk = width
    } else if width < Self.wideFrom {
      kind = .beside
      panels = min(max(width * 0.46, 380), 480).rounded()
      talk = width - panels
    } else {
      kind = .wide
      talk = min(max(width * 0.36, 420), 500).rounded()
      panels = width - talk
    }
  }

  var columns: Int { kind == .wide ? 2 : 1 }

  /// Whether the conversation is always on screen, so asking about something never turns the page.
  var showsTalk: Bool { kind != .phone }
}

extension EnvironmentValues {
  @Entry var mobileLayout = MobileLayout(width: 402)
}

/// Where each panel goes when the panels take more than one column: in their order, each into the column that is
/// shortest so far, the leftmost when two are as short. Read down the columns, they keep the page's order.
enum PanelColumns {
  /// A height for a panel not measured yet.
  static let unmeasured: CGFloat = 300

  static func assign(_ heights: [CGFloat?], columns: Int, gap: CGFloat = Metrics.gap) -> [Int] {
    guard columns > 1 else { return heights.map { _ in 0 } }
    var filled = [CGFloat](repeating: 0, count: columns)
    return heights.map { height in
      let column = filled.indices.min { filled[$0] < filled[$1] } ?? 0
      filled[column] += (height ?? unmeasured) + gap
      return column
    }
  }
}
