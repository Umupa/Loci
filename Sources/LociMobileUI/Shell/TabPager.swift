import SwiftUI

/// Pages side by side that the finger swipes between, kept in step with a capsule of tabs. It takes only the room
/// it is offered, never its screen-tall pages' height, so what floats over it, such as the composer, stays above the
/// keyboard.
struct TabPager<Tab: Hashable, Page: View>: View {
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  let tabs: [Tab]
  @Binding var selection: Tab
  @ViewBuilder let page: (Tab) -> Page
  @State private var position: Tab?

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
    .onAppear { position = selection }
    .onChange(of: position) {
      if let position, position != selection { selection = position }
    }
    .onChange(of: selection) {
      guard position != selection else { return }
      withAnimation(Motion.glide(reduced: reduceMotion)) { position = selection }
    }
  }
}
