import SwiftUI

/// Observed scroll offset of a `TabPager`, read only by `TabPill` so swiping does not re-evaluate parent shells.
@MainActor
@Observable
final class PagerProgress {
  var value: CGFloat?
}

/// Pages side by side that the finger swipes between, kept in step with a capsule of tabs: `progress` follows the
/// pages as they move, for the capsule's thumb to move with them, and a tab is chosen only once the pages come to
/// rest on it. It takes only the room it is offered, never its screen-tall pages' height, so what floats over it,
/// such as the composer, stays above the keyboard.
struct TabPager<Tab: Hashable, Page: View>: View {
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  let tabs: [Tab]
  @Binding var selection: Tab
  let progress: PagerProgress
  @ViewBuilder let page: (Tab) -> Page
  @State private var position: Tab?
  @State private var settling: PageSettling<Tab>?
  @State private var visited: VisitedTabs<Tab>
  @State private var drag = PagerDragState()

  init(
    tabs: [Tab], selection: Binding<Tab>, progress: PagerProgress, @ViewBuilder page: @escaping (Tab) -> Page
  ) {
    self.tabs = tabs
    _selection = selection
    self.progress = progress
    self.page = page
    _visited = State(initialValue: VisitedTabs(initial: selection.wrappedValue))
  }

  var body: some View {
    Color.clear.overlay { pages }
  }

  private var pages: some View {
    ScrollView(.horizontal) {
      HStack(spacing: 0) {
        ForEach(tabs, id: \.self) { tab in
          Group {
            if visited.isMounted(tab, current: selection) {
              page(tab)
            } else {
              Color.clear
            }
          }
          .containerRelativeFrame([.horizontal, .vertical])
          .id(tab)
        }
      }
      .scrollTargetLayout()
    }
    .scrollTargetBehavior(.paging)
    .scrollIndicators(.hidden)
    .scrollPosition(id: $position)
    .onScrollGeometryChange(for: CGFloat.self) { geometry in
      geometry.containerSize.width > 0 ? geometry.contentOffset.x / geometry.containerSize.width : 0
    } action: { _, pages in
      if progress.value != pages { progress.value = pages }
      if drag.active, visited.needsReveal(around: pages, in: tabs) {
        visited.reveal(around: pages, in: tabs)
      }
    }
    .onScrollPhaseChange { _, phase in
      drag.active = phase == .tracking || phase == .interacting || phase == .decelerating
      if drag.active, let current = progress.value, visited.needsReveal(around: current, in: tabs) {
        visited.reveal(around: current, in: tabs)
      }
      if phase.isScrolling {
        settling?.began()
      } else if let position, let page = settling?.ended(at: position) {
        visited.visit(page)
        selection = page
      }
    }
    .onAppear {
      position = selection
      settling = PageSettling(selection: selection)
      visited.visit(selection)
    }
    .onChange(of: position) {
      if let position, let page = settling?.passed(position) {
        visited.visit(page)
        selection = page
      }
    }
    .onChange(of: selection) {
      visited.visit(selection)
      settling?.chose(selection)
      guard position != selection else { return }
      withAnimation(Motion.glide(reduced: reduceMotion)) { position = selection }
    }
  }
}

/// Non-observed drag flag so scroll phase changes never invalidate `TabPager.body`.
@MainActor
private final class PagerDragState {
  var active = false
}
