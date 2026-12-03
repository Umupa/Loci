import SwiftUI

/// Where a swipe in from the left edge has taken a page, and whether letting go there goes back.
struct BackSwipe: Equatable {
  /// How far in from the left edge a swipe has to start.
  static let edge: CGFloat = 24

  var offset: CGFloat = 0

  /// Follows the finger, never past where the page began.
  mutating func move(by translation: CGFloat) {
    offset = max(translation, 0)
  }

  /// Letting go goes back once the page is a third of the way off, or is thrown toward the right.
  func goesBack(predicted: CGFloat, width: CGFloat) -> Bool {
    offset > width / 3 || (predicted > width / 2 && offset > 20)
  }
}

extension View {
  /// A page pushed over others that a swipe in from its left edge drags away under the finger: let go far enough
  /// and it slides off and `back` runs; otherwise it springs back.
  func swipesBack(_ back: @escaping () -> Void) -> some View {
    modifier(SwipesBack(back: back))
  }
}

private struct SwipesBack: ViewModifier {
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  let back: () -> Void
  @State private var swipe = BackSwipe()
  @State private var width: CGFloat = 0

  func body(content: Content) -> some View {
    content
      .offset(x: swipe.offset)
      .overlay(alignment: .leading) {
        Color.clear
          .frame(width: BackSwipe.edge)
          .contentShape(.rect)
          .gesture(drag)
      }
      .onGeometryChange(for: CGFloat.self, of: \.size.width) { width = $0 }
  }

  private var drag: some Gesture {
    DragGesture(minimumDistance: 8, coordinateSpace: .global)
      .onChanged { value in swipe.move(by: value.translation.width) }
      .onEnded { value in
        if swipe.goesBack(predicted: value.predictedEndTranslation.width, width: width) {
          withAnimation(.smooth(duration: reduceMotion ? 0.15 : 0.28)) {
            swipe.offset = width
          } completion: {
            var still = Transaction()
            still.disablesAnimations = true
            withTransaction(still) {
              back()
              swipe = BackSwipe()
            }
          }
        } else {
          withAnimation(Motion.spring(reduced: reduceMotion)) { swipe = BackSwipe() }
        }
      }
  }
}
