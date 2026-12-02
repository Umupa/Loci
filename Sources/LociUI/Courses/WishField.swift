import SwiftUI

/// The field a course starts from, shaped like a conversation's: it grows to eight lines for as much as the
/// person wants to say, Shift-Return breaks a line, and Return or the send button hands it all over. The button
/// fills with amber once there is something to send.
struct WishField: View {
  @Binding var text: String
  let send: (String) -> Void
  @State private var selection: TextSelection?
  @FocusState private var focused: Bool

  var body: some View {
    let ready = !wish.isEmpty
    let shape = RoundedRectangle(cornerRadius: Radius.composer, style: .circular)
    let inset = (Size.composerHeight - Size.composerButton) / 2
    HStack(alignment: .bottom, spacing: Spacing.s) {
      WishStar()
        .foregroundStyle(Palette.accent)
        .frame(width: 18, height: 18)
        .padding(.bottom, (Size.composerHeight - 18) / 2)
      TextField(text: $text, selection: $selection, axis: .vertical) {
        Text(.loci("course.wish"))
      }
      .textFieldStyle(.plain)
      .font(.system(size: 15))
      .lineSpacing(3)
      .lineLimit(1...8)
      .foregroundStyle(Palette.ink)
      .focused($focused)
      .onSubmit(submit)
      .onKeyPress(.return, phases: .down) { press in
        switch ComposerKey(press.modifiers) {
        case .newLine:
          (text, selection) = ComposerKey.newLine(in: text, at: selection)
          return .handled
        case .send:
          submit()
          return .handled
        case .field:
          return .ignored
        }
      }
      .padding(.vertical, (Size.composerHeight - 20) / 2)
      Button(action: submit) {
        Image(systemName: Symbols.send)
          .font(.system(size: 13, weight: .bold))
          .foregroundStyle(ready ? Palette.onAccent : Palette.inkMuted)
          .frame(width: Size.composerButton, height: Size.composerButton)
          .background(Circle().fill(ready ? Palette.accent : Palette.fillStrong))
          .scaleEffect(ready ? 1 : 0.94)
          .animation(.spring(duration: 0.3, bounce: 0.45), value: ready)
      }
      .buttonStyle(.plain)
      .disabled(!ready)
      .padding(.bottom, inset)
      .accessibilityLabel(Text(.loci("course.start")))
    }
    .padding(.leading, 18)
    .padding(.trailing, inset)
    .frame(minHeight: Size.composerHeight)
    .background {
      shape.fill(.ultraThinMaterial)
      shape.fill(Palette.composerGlass)
    }
    .anchorPreference(key: GrowthOrigins.self, value: .bounds) { [.wish: $0] }
    .overlay(shape.strokeBorder(Palette.composerEdge, lineWidth: Size.hairline))
    .shadow(color: .black.opacity(0.18), radius: 15, y: 8)
    .contentShape(shape)
    .onTapGesture { focused = true }
  }

  private var wish: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

  private func submit() {
    guard !wish.isEmpty else { return }
    send(wish)
  }
}

/// Two four-pointed stars, a large and a small: a wish being made.
struct WishStar: View {
  var body: some View {
    Canvas { context, size in
      let unit = min(size.width, size.height) / 18
      context.scaleBy(x: unit, y: unit)
      context.stroke(
        star(center: CGPoint(x: 9, y: 7), reach: 5.5), with: .foreground,
        style: StrokeStyle(lineWidth: 1.5 / unit * 0.9, lineJoin: .round))
      context.stroke(
        star(center: CGPoint(x: 14.5, y: 14.5), reach: 2), with: .foreground,
        style: StrokeStyle(lineWidth: 1.5 / unit * 0.9, lineJoin: .round))
    }
    .accessibilityHidden(true)
  }

  private func star(center: CGPoint, reach: CGFloat) -> Path {
    var path = Path()
    let bend = reach * 0.18
    path.move(to: CGPoint(x: center.x, y: center.y - reach))
    path.addQuadCurve(
      to: CGPoint(x: center.x + reach, y: center.y), control: CGPoint(x: center.x + bend, y: center.y - bend))
    path.addQuadCurve(
      to: CGPoint(x: center.x, y: center.y + reach), control: CGPoint(x: center.x + bend, y: center.y + bend))
    path.addQuadCurve(
      to: CGPoint(x: center.x - reach, y: center.y), control: CGPoint(x: center.x - bend, y: center.y + bend))
    path.addQuadCurve(
      to: CGPoint(x: center.x, y: center.y - reach), control: CGPoint(x: center.x - bend, y: center.y - bend))
    path.closeSubpath()
    return path
  }
}
