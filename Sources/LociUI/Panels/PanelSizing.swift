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
  /// Keeps the height the bottom edge was dragged to, whatever each page holds; `nil` stands the panel back
  /// at the usual height.
  let resize: (CGFloat?) -> Void
}

/// The bottom edge of a panel. Pointing at it shows a short grip; dragging lengthens it, turns it amber and
/// takes the panel's foot with the pointer, the same on every page of the panel. A double click stands the
/// panel back at the usual height.
struct PanelBottomEdge: View {
  @Binding var reaching: CGFloat?
  /// Starts a drag and says how tall the panel's content stands as it starts.
  let begin: () -> CGFloat
  let settle: (CGFloat) -> Void
  let reset: () -> Void
  @Environment(\.reducesMotion) private var reduceMotion
  @State private var start: CGFloat?
  @State private var pointed = false

  var body: some View {
    let dragging = start != nil
    Color.clear
      .frame(height: 12)
      .contentShape(Rectangle())
      .overlay {
        Capsule()
          .fill(dragging ? Palette.accent : Palette.lineStrong)
          .frame(width: dragging ? 56 : 36, height: 4)
          .opacity(pointed || dragging ? 1 : 0)
          .scaleEffect(x: pointed || dragging ? 1 : 0.6)
          .animation(reduceMotion ? nil : Motion.standard, value: pointed)
          .animation(reduceMotion ? nil : Motion.standard, value: dragging)
      }
      .offset(y: 6)
      .pointerStyle(.rowResize)
      .onHover { pointed = $0 }
      .gesture(
        DragGesture(minimumDistance: 1, coordinateSpace: .global)
          .onChanged { value in
            let start = start ?? begin()
            if self.start == nil { self.start = start }
            reaching = TalkLayout.clamp(start + value.translation.height, to: TalkLayout.panelHeights)
          }
          .onEnded { _ in
            guard let reached = reaching else { return }
            settle(reached)
            start = nil
            reaching = nil
          }
      )
      .simultaneousGesture(TapGesture(count: 2).onEnded(reset))
      .accessibilityHidden(true)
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
