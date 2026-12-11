import LociModel
import SwiftUI

/// Isolated pointer hover state for a single panel card so hovering never re-evaluates the card's rows or charts.
@MainActor
@Observable
final class PanelHover {
  var pointed = false
}

extension EnvironmentValues {
  /// Whether the pointer is on the panel, so the parts that only matter to a hand reaching for them show.
  @Entry var panelPointed = false
  /// Per-panel observable hover state read only by rows that react to hover.
  @Entry var panelHover: PanelHover?
  /// How tall this panel stands before it is opened out, and how to keep a new height; nowhere to keep one,
  /// and the panel stands at the usual height.
  @Entry var panelSizing: PanelSizing?
}

/// Fades the bottom of a clipped panel into the opaque card surface without an offscreen alpha mask.
struct PanelFadeOverlay: View {
  let height: CGFloat?

  var body: some View {
    if let height {
      LinearGradient(
        stops: [
          .init(color: Palette.surface.opacity(0.3), location: 0),
          .init(color: Palette.surface, location: 0.9),
        ],
        startPoint: .top, endPoint: .bottom
      )
      .frame(height: height)
      .allowsHitTesting(false)
    }
  }
}

extension PanelBody {
  /// What the panel shows apart from its items, skipping allocation when no section carries items.
  var face: PanelBody {
    switch self {
    case .rows(let rows):
      guard Self.hasItems(in: rows) else { return self }
      return .rows(Self.strippingItems(rows))
    case .pages(let pages):
      guard pages.contains(where: { Self.hasItems(in: $0.rows) }) else { return self }
      return .pages(pages.map { PanelPage(name: $0.name, rows: Self.strippingItems($0.rows)) })
    }
  }

  private static func hasItems(in rows: [PanelRow]) -> Bool {
    rows.contains { row in
      if case .items(let section) = row { return !section.items.isEmpty }
      return false
    }
  }

  private static func strippingItems(_ rows: [PanelRow]) -> [PanelRow] {
    rows.map { row in
      guard case .items(var section) = row, !section.items.isEmpty else { return row }
      section.items = []
      return .items(section)
    }
  }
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
