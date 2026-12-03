import LociGlance
import LociReaderKit
import SwiftUI

/// How far the episode has played, as a thin amber ring round the companion's face: faint while paused, gone once
/// nothing is playing.
struct ListenRing: View {
  @Environment(\.listening) private var listening
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  let diameter: CGFloat

  static let width: CGFloat = 2
  static let gap: CGFloat = 2.5

  var body: some View {
    ZStack {
      if let item = listening?.item {
        let player = listening?.player
        let playing = player?.playing == true
        ZStack {
          Circle().stroke(Ink.line, lineWidth: Self.width)
          Circle()
            .trim(from: 0, to: Self.progress(player?.time ?? .zero, of: player?.length ?? item.length))
            .stroke(Ink.accent, style: StrokeStyle(lineWidth: Self.width, lineCap: .round))
            .rotationEffect(.degrees(-90))
        }
        .frame(width: diameter + (Self.gap + Self.width) * 2, height: diameter + (Self.gap + Self.width) * 2)
        .opacity(playing ? 1 : 0.4)
        .transition(.opacity.combined(with: .scale(scale: 0.86)))
        .animation(Motion.glide(reduced: reduceMotion), value: playing)
      }
    }
    .animation(Motion.glide(reduced: reduceMotion), value: listening?.item?.id)
    .allowsHitTesting(false)
    .accessibilityHidden(true)
  }

  /// From 0 to 1; nothing until the length is known.
  static func progress(_ time: Duration, of length: Duration?) -> CGFloat {
    guard let length, length > .zero else { return 0 }
    return CGFloat(min(max(time / length, 0), 1))
  }
}
