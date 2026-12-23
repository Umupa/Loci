import Observation
import SwiftUI

/// Holds how far down the reader has scrolled so only `ReadingLine` invalidates during 120Hz scrolling.
@MainActor
@Observable
final class ScrollProgressBox {
  var share = 0.0

  func update(_ next: Double) {
    let clamped = min(max(next, 0), 1)
    guard clamped == 0 || clamped == 1 || abs(clamped - share) >= 0.002 else { return }
    share = clamped
  }
}

/// A thin amber line along the top of the text, as long as the share of it read.
struct ReadingLine: View {
  let share: Double

  var body: some View {
    GeometryReader { frame in
      Rectangle().fill(Palette.accent)
        .frame(width: frame.size.width * min(max(share, 0), 1), height: 2)
        .animation(.linear(duration: 0.2), value: share)
    }
    .frame(height: 2)
    .allowsHitTesting(false)
  }
}

/// Observes `ScrollProgressBox` without invalidating the surrounding reader view.
struct ObservedReadingLine: View {
  let progress: ScrollProgressBox
  var overrideShare: Double?

  var body: some View {
    ReadingLine(share: overrideShare ?? progress.share)
  }
}
