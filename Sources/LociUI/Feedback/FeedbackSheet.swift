import SwiftUI

/// The card over the window while feedback is given: the picture, with boxes dragged out on it, and a line to say
/// what went wrong. Return sends it; Escape or a click beside the card drops it.
struct FeedbackSheet: View {
  let draft: FeedbackDraft
  let send: (String, [CGRect]) -> Void
  let cancel: () -> Void
  @State private var note: String
  @State private var boxes: [CGRect]
  @FocusState private var typing: Bool

  init(
    draft: FeedbackDraft, note: String = "", boxes: [CGRect] = [], send: @escaping (String, [CGRect]) -> Void,
    cancel: @escaping () -> Void
  ) {
    self.draft = draft
    self.send = send
    self.cancel = cancel
    _note = State(initialValue: note)
    _boxes = State(initialValue: boxes)
  }

  var body: some View {
    GeometryReader { room in
      ZStack {
        Palette.scrim.contentShape(Rectangle()).ignoresSafeArea().onTapGesture(perform: cancel)
        let shown = pictureSize(in: room.size)
        VStack(spacing: Spacing.s) {
          FeedbackCanvas(picture: draft.picture, boxes: $boxes).frame(width: shown.width, height: shown.height)
          line
        }
        .frame(width: shown.width)
        .padding(Spacing.s)
        .solidGlass(in: RoundedRectangle(cornerRadius: Radius.sheet, style: .continuous))
        .shadow(color: .black.opacity(0.3), radius: 40, y: 30)
      }
      .frame(width: room.size.width, height: room.size.height)
    }
    .onExitCommand(perform: cancel)
    .onAppear { typing = true }
  }

  private var line: some View {
    HStack(spacing: Spacing.xs) {
      TextField(text: $note, prompt: Text(.loci("feedback.prompt"))) { EmptyView() }
        .textFieldStyle(.plain)
        .font(.system(size: 14))
        .foregroundStyle(Palette.ink)
        .focused($typing)
        .onSubmit(submit)
      Button(action: submit) {
        Image(systemName: Symbols.send)
          .font(.system(size: 13, weight: .bold))
          .foregroundStyle(empty ? Palette.inkFaint : Palette.onAccent)
          .frame(width: Size.updateButton, height: Size.updateButton)
          .background(Circle().fill(empty ? Palette.fill : Palette.accent))
      }
      .buttonStyle(PressStyle())
      .disabled(empty)
      .accessibilityLabel(Text(.loci("feedback.send")))
    }
    .padding(.leading, Spacing.s)
    .padding(.trailing, 6)
    .frame(height: Size.updateButton + 12)
    .background(Palette.fill, in: Capsule())
  }

  /// As large as the room allows, keeping the picture's proportions.
  private func pictureSize(in room: CGSize) -> CGSize {
    let widest = max(min(room.width - Size.feedbackMargin * 2, Size.feedbackCardWidth) - Spacing.s * 2, 1)
    let tallest = max(room.height * Size.feedbackPictureShare, 1)
    let aspect = CGFloat(draft.picture.width) / CGFloat(max(draft.picture.height, 1))
    return tallest * aspect <= widest
      ? CGSize(width: tallest * aspect, height: tallest) : CGSize(width: widest, height: widest / aspect)
  }

  private var empty: Bool { note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

  private func submit() {
    guard !empty else { return }
    send(note, boxes)
  }
}

/// The picture, on which a drag draws a box and a click on a box takes it away. Boxes are kept as fractions of the
/// picture from its top left, whatever size it is shown at.
private struct FeedbackCanvas: View {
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
        mark(box, in: size).onTapGesture { boxes.remove(at: index) }
      }
      if let drawing { mark(drawing, in: size).allowsHitTesting(false) }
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

  private func mark(_ box: CGRect, in size: CGSize) -> some View {
    RoundedRectangle(cornerRadius: Size.feedbackBoxLine, style: .continuous)
      .strokeBorder(Palette.accent, lineWidth: Size.feedbackBoxLine)
      .contentShape(Rectangle())
      .frame(width: box.width * size.width, height: box.height * size.height)
      .offset(x: box.minX * size.width, y: box.minY * size.height)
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

/// The button at the foot of the sidebar that begins feedback.
struct FeedbackButton: View {
  @Environment(\.feedback) private var feedback
  @State private var hovering = false

  var body: some View {
    if let feedback {
      Button(action: feedback.begin) {
        Image(systemName: Symbols.feedback)
          .font(.system(size: 13))
          .foregroundStyle(hovering ? Palette.ink : Palette.sidebarInkMuted)
          .frame(width: Size.updateButton, height: Size.updateButton)
          .background(Circle().fill(hovering ? Palette.fill : Color.clear))
          .contentShape(Circle())
      }
      .buttonStyle(PressStyle())
      .onHover { hovering = $0 }
      .help(Text(.loci("feedback.button")))
      .accessibilityLabel(Text(.loci("feedback.button")))
    }
  }
}
