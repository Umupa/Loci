import LociGlance
import SwiftUI

/// A glass capsule of tabs with a thumb that springs to the one chosen.
struct TabPill<Tab: Hashable>: View {
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  let tabs: [Tab]
  @Binding var selection: Tab
  var width: CGFloat = Metrics.tabWidth
  let name: (Tab) -> LocalizedStringResource
  @Namespace private var thumb

  var body: some View {
    HStack(spacing: 0) {
      ForEach(tabs, id: \.self) { tab in
        let chosen = tab == selection
        Button {
          withAnimation(Motion.spring(reduced: reduceMotion)) { selection = tab }
        } label: {
          Text(name(tab))
            .font(Typeface.tab)
            .foregroundStyle(chosen ? AnyShapeStyle(Ink.thumbInk) : AnyShapeStyle(Ink.inkMuted))
            .frame(width: width, height: Metrics.tabHeight)
            .background {
              if chosen {
                Capsule().fill(Ink.thumb)
                  .shadow(color: .black.opacity(0.22), radius: 7, y: 4)
                  .matchedGeometryEffect(id: "thumb", in: thumb)
              }
            }
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .pointerHighlight()
        .accessibilityAddTraits(chosen ? .isSelected : [])
      }
    }
    .padding(Metrics.pillInset)
    .lociGlass(in: .capsule)
  }
}
