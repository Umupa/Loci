import LociGlance
import SwiftUI

/// The darkened camera around a clear rounded square, with amber corners; while pairing, a spinner in it.
struct ScanFrame: View {
  let connecting: Bool
  static let side: CGFloat = 248
  static let corner: CGFloat = 40

  var body: some View {
    ZStack {
      Rectangle()
        .fill(.black.opacity(0.45))
        .overlay {
          RoundedRectangle(cornerRadius: Self.corner, style: .continuous)
            .frame(width: Self.side, height: Self.side)
            .blendMode(.destinationOut)
        }
        .compositingGroup()
        .ignoresSafeArea()
      RoundedRectangle(cornerRadius: Self.corner, style: .continuous)
        .stroke(Ink.accent, style: StrokeStyle(lineWidth: 4, lineCap: .round))
        .mask { Corners(side: Self.side, reach: 56) }
        .frame(width: Self.side, height: Self.side)
      if connecting {
        ProgressView().controlSize(.large).tint(.white)
      }
    }
    .allowsHitTesting(false)
  }
}

/// Four squares at the corners of a square, so only the corners of what they mask show.
private struct Corners: View {
  let side: CGFloat
  let reach: CGFloat

  var body: some View {
    ZStack {
      ForEach(0..<4, id: \.self) { index in
        Rectangle()
          .frame(width: reach, height: reach)
          .frame(
            maxWidth: .infinity, maxHeight: .infinity,
            alignment: [.topLeading, .topTrailing, .bottomLeading, .bottomTrailing][index])
      }
    }
    .frame(width: side + 8, height: side + 8)
  }
}
