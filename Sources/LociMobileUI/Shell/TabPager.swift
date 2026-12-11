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

  var body: some View {
    Color.clear.overlay { pages }
  }

  private var pages: some View {
    ScrollView(.horizontal) {
      HStack(spacing: 0) {
        ForEach(tabs, id: \.self) { tab in
          page(tab).containerRelativeFrame([.horizontal, .vertical]).id(tab)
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
    }
    .onScrollPhaseChange { _, phase in
      if phase.isScrolling {
        settling?.began()
      } else if let position, let page = settling?.ended(at: position) {
        selection = page
      }
    }
    .onAppear {
      position = selection
      settling = PageSettling(selection: selection)
    }
    .onChange(of: position) {
      if let position, let page = settling?.passed(position) { selection = page }
    }
    .onChange(of: selection) {
      settling?.chose(selection)
      guard position != selection else { return }
      withAnimation(Motion.glide(reduced: reduceMotion)) { position = selection }
    }
  }
}
