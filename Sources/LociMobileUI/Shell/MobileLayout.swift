import SwiftUI

/// How the interface is laid out in a window of a given width. Only the width counts, never the device or its
/// size class, as an iPad's windows can be dragged to any width.
struct MobileLayout: Equatable {
  enum Kind: Equatable {
    /// Compact window: the library alone, with reading pushed over it.
    case phone
    /// Wide window: the library sidebar beside the reading pane.
    case split
  }

  let kind: Kind
  /// The width of the library column, its margins included.
  let sidebar: CGFloat
  /// The width of the reading column, its margins included.
  let detail: CGFloat

  /// From this width the library stays beside the reading pane.
  static let splitFrom: CGFloat = 720

  init(width: CGFloat) {
    if width < Self.splitFrom {
      kind = .phone
      sidebar = width
      detail = width
    } else {
      kind = .split
      sidebar = min(max(width * 0.36, 320), 400).rounded()
      detail = width - sidebar
    }
  }

  /// Whether the library and reading pane appear side by side.
  var isSplit: Bool { kind == .split }
}

extension EnvironmentValues {
  @Entry var mobileLayout = MobileLayout(width: 402)
}
