import SwiftUI

/// The picture, on which a drag draws a box and a click on a box takes it away. Boxes are kept as fractions of the
/// picture from its top left, whatever size it is shown at.
struct FeedbackCanvas: View {
  let picture: CGImage
  @Binding var boxes: [CGRect]
  @State private var drawing: CGRect?

  var body: some View {
    Image(decorative: picture, scale: 1)
      .resizable()
      .aspectRatio(contentMode: .fit)
      .clipShape(RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
      .overlay {
        RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
          .stroke(Palette.lineStrong, lineWidth: Size.hairline)
      }
      .overlay { GeometryReader { shown in marks(in: shown.size) } }
  }

  private func marks(in size: CGSize) -> some View {
    ZStack(alignment: .topLeading) {
      Color.clear.contentShape(Rectangle())
      ForEach(Array(boxes.enumerated()), id: \.offset) { index, box in
        FeedbackMark(box: box, size: size).onTapGesture { boxes.remove(at: index) }
      }
      if let drawing { FeedbackMark(box: drawing, size: size).allowsHitTesting(false) }
    }
    .pointerStyle(.rectSelection)
    .gesture(
      DragGesture(minimumDistance: 2)
        .onChanged { drag in drawing = Self.box(from: drag.startLocation, to: drag.location, in: size) }
        .onEnded { drag in
          drawing = nil
          let box = Self.box(from: drag.startLocation, to: drag.location, in: size)
          if box.width * size.width >= Size.feedbackSmallestBox, box.height * size.height >= Size.feedbackSmallestBox {
            boxes.append(box)
          }
        })
  }

  private static func box(from start: CGPoint, to end: CGPoint, in size: CGSize) -> CGRect {
    guard size.width > 0, size.height > 0 else { return .zero }
    let clamp = { (point: CGPoint) in
      CGPoint(x: min(max(point.x, 0), size.width) / size.width, y: min(max(point.y, 0), size.height) / size.height)
    }
    let (a, b) = (clamp(start), clamp(end))
    return CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
  }
}

/// The boxes on a picture shown at `size`, not to be touched: the attachment on the feedback card.
struct FeedbackMarks: View {
  let boxes: [CGRect]
  let size: CGSize

  var body: some View {
    ZStack(alignment: .topLeading) {
      Color.clear
      ForEach(Array(boxes.enumerated()), id: \.offset) { _, box in
        FeedbackMark(box: box, size: size, line: 1.5)
      }
    }
    .allowsHitTesting(false)
  }
}

/// One amber box on the picture.
private struct FeedbackMark: View {
  let box: CGRect
  let size: CGSize
  var line = Size.feedbackBoxLine

  var body: some View {
    RoundedRectangle(cornerRadius: line, style: .continuous)
      .strokeBorder(Palette.Marked.fill, lineWidth: line)
      .contentShape(Rectangle())
      .frame(width: box.width * size.width, height: box.height * size.height)
      .offset(x: box.minX * size.width, y: box.minY * size.height)
  }
}
