import LociGlance
import SwiftUI

/// A glass capsule of tabs with a thumb under the one chosen. Given the `progress` of the pages under it, the
/// thumb rides along with them as they move, and the tab most on screen is lit; otherwise it springs to the tab
/// chosen.
struct TabPill<Tab: Hashable>: View {
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  let tabs: [Tab]
  @Binding var selection: Tab
  var progress: PagerProgress?
  var width: CGFloat = Metrics.tabWidth
  let name: (Tab) -> LocalizedStringResource

  var body: some View {
    let current = progress?.value
    let track = TabTrack(count: tabs.count, width: width)
    let chosen = CGFloat(tabs.firstIndex(of: selection) ?? 0)
    let place = current ?? chosen
    let lit = track.nearest(to: place)
    HStack(spacing: 0) {
      ForEach(Array(tabs.enumerated()), id: \.element) { index, tab in
        Button {
          withAnimation(Motion.spring(reduced: reduceMotion)) { selection = tab }
        } label: {
          Text(name(tab))
            .font(Typeface.tab)
            .foregroundStyle(index == lit ? AnyShapeStyle(Ink.thumbInk) : AnyShapeStyle(Ink.inkMuted))
            .frame(width: width, height: Metrics.tabHeight)
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .pointerHighlight()
        .accessibilityAddTraits(tab == selection ? .isSelected : [])
      }
    }
    .background(alignment: .leading) {
      Capsule().fill(Ink.thumb)
        .shadow(color: .black.opacity(0.16), radius: 4, y: 2)
        .frame(width: width, height: Metrics.tabHeight)
        .offset(x: track.offset(at: place))
        .animation(current == nil ? Motion.spring(reduced: reduceMotion) : nil, value: place)
    }
    .animation(.easeOut(duration: 0.15), value: lit)
    .padding(Metrics.pillInset)
    .lociGlass(in: .capsule)
  }
}
