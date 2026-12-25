import SwiftUI

/// Where a long column is scrolled to, kept apart from the view that scrolls so only its rail follows each frame.
@MainActor @Observable
final class ScrollTrack {
  var offset: CGFloat = 0
  var visible: CGFloat = 0
  var content: CGFloat = 0
}

/// A thin scroller that stays in sight beside a column longer than its page, as long as there is more to read: a
/// faint thumb as long as the page's share of the whole, thickening under the pointer, dragged or clicked to move.
struct ScrollRail: View {
  let track: ScrollTrack
  /// Room kept clear at the top and the foot, under the page's bars.
  var insets = EdgeInsets()
  let scroll: (CGFloat) -> Void
  @State private var hovering = false
  @State private var grab: CGFloat?
  @Environment(\.reducesMotion) private var reduceMotion

  var body: some View {
    GeometryReader { frame in
      let height = frame.size.height
      if let thumb = Self.thumb(offset: track.offset, visible: track.visible, content: track.content, height: height) {
        let raised = hovering || grab != nil
        ZStack(alignment: .top) {
          Capsule().fill(Palette.fill).opacity(raised ? 1 : 0)
          Capsule()
            .fill(raised ? Palette.inkMuted.opacity(0.7) : Palette.inkFaint.opacity(0.7))
            .frame(height: thumb.upperBound - thumb.lowerBound)
            .offset(y: thumb.lowerBound)
        }
        .frame(width: raised ? 7 : 4)
        .frame(width: Self.width, alignment: .center)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .gesture(drag(thumb: thumb, height: height))
        .animation(reduceMotion ? nil : Motion.quick, value: raised)
      }
    }
    .padding(insets)
    .frame(width: Self.width)
    .accessibilityHidden(true)
  }

  private func drag(thumb: ClosedRange<CGFloat>, height: CGFloat) -> some Gesture {
    DragGesture(minimumDistance: 0)
      .onChanged { drag in
        let length = thumb.upperBound - thumb.lowerBound
        let hold = grab ?? (thumb.contains(drag.startLocation.y) ? drag.startLocation.y - thumb.lowerBound : length / 2)
        grab = hold
        scroll(
          Self.offset(
            thumbTop: drag.location.y - hold, thumbLength: length, visible: track.visible, content: track.content,
            height: height))
      }
      .onEnded { _ in grab = nil }
  }

  static let width: CGFloat = 14

  /// Where the thumb runs along a rail `height` tall, or `nil` when the whole column fits on its page.
  static func thumb(offset: CGFloat, visible: CGFloat, content: CGFloat, height: CGFloat) -> ClosedRange<CGFloat>? {
    guard content > visible + 1, visible > 0, height > 0 else { return nil }
    let length = min(max(height * visible / content, minimumThumb), height)
    let share = min(max(offset / (content - visible), 0), 1)
    let top = (height - length) * share
    return top...(top + length)
  }

  /// The scroll offset that brings the thumb's top to `thumbTop`.
  static func offset(
    thumbTop: CGFloat, thumbLength: CGFloat, visible: CGFloat, content: CGFloat, height: CGFloat
  ) -> CGFloat {
    let run = max(height - thumbLength, 1)
    return min(max(thumbTop / run, 0), 1) * max(content - visible, 0)
  }

  /// The shortest the thumb gets, however long the column.
  static let minimumThumb: CGFloat = 28
}

extension View {
  /// Keeps `track` told where this scroll view is scrolled to, for a `ScrollRail` beside it.
  func scrollTracked(by track: ScrollTrack) -> some View {
    onScrollGeometryChange(
      for: [CGFloat].self, of: { [$0.contentOffset.y, $0.containerSize.height, $0.contentSize.height] }
    ) { _, sizes in
      track.offset = sizes[0]
      track.visible = sizes[1]
      track.content = sizes[2]
    }
  }
}
