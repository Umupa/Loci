import SwiftUI

extension EnvironmentValues {
  /// Whether the pointer is on the panel, so the parts that only matter to a hand reaching for them show.
  @Entry var panelPointed = false
  /// How tall this panel stands before it is opened out, and how to keep a new height; nowhere to keep one,
  /// and the panel stands at the usual height.
  @Entry var panelSizing: PanelSizing?
}

/// A panel's own height as the page keeps it.
struct PanelSizing {
  let height: CGFloat?
  /// Keeps the height the bottom edge was dragged to; `nil` stands the panel back at the usual height.
  let resize: (CGFloat?) -> Void
}

/// The bottom edge of a panel, dragged up or down to cut the panel shorter or let it stand taller; the cut
/// still falls after a whole row. A double click stands it back at the usual height.
struct PanelBottomEdge: View {
  @Binding var reaching: CGFloat?
  /// How tall the content stands as the drag starts.
  let from: () -> CGFloat
  let settle: (CGFloat?) -> Void
  @State private var start: CGFloat?

  var body: some View {
    Color.clear
      .frame(height: 10)
      .contentShape(Rectangle())
      .offset(y: 5)
      .pointerStyle(.rowResize)
      .gesture(
        DragGesture(minimumDistance: 1, coordinateSpace: .global)
          .onChanged { value in
            let start = start ?? from()
            self.start = start
            reaching = TalkLayout.clamp(start + value.translation.height, to: TalkLayout.panelHeights)
          }
          .onEnded { _ in
            let reached = reaching
            start = nil
            reaching = nil
            settle(reached)
          }
      )
      .simultaneousGesture(TapGesture(count: 2).onEnded { settle(nil) })
  }
}

/// The heights the page keeps for its panels, by key, and how to keep a new one.
struct PanelHeights {
  let heights: [String: CGFloat]
  let resize: (String, CGFloat?) -> Void

  func sizing(for key: String) -> PanelSizing {
    PanelSizing(height: heights[key]) { resize(key, $0) }
  }
}

extension EnvironmentValues {
  /// Where the main page keeps its panels' heights; elsewhere panels stand at the usual height.
  @Entry var panelHeights: PanelHeights?
}
