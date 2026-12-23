import SwiftUI

/// Shows or plays only the key points: a circular icon button that harmonizes with round transport and reader
/// controls, amber with dark ink while active.
struct OnlyKeyPointsButton: View {
  @Binding var on: Bool
  @State private var hovering = false

  var body: some View {
    Button {
      withAnimation(Motion.quick) { on.toggle() }
    } label: {
      FoldOthers()
        .stroke(style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
        .frame(width: 15, height: 15)
        .foregroundStyle(on ? Palette.onAccent : hovering ? Palette.ink : Palette.inkMuted)
        .frame(width: Size.iconButton, height: Size.iconButton)
        .background(
          Circle().fill(on ? Palette.accent : hovering ? Palette.fillStrong : .clear)
        )
        .contentShape(Circle())
    }
    .buttonStyle(PressStyle())
    .onHover { hovering = $0 }
    .help(Text(.loci("keypoints.only")))
    .accessibilityLabel(Text(.loci("keypoints.only")))
    .accessibilityAddTraits(on ? .isSelected : [])
  }
}

/// Surrounding passages folded into the focal key point: a compact highlighted bar in the middle with inward
/// fold chevrons above and below.
struct FoldOthers: Shape {
  func path(in rect: CGRect) -> Path {
    let x = { (share: CGFloat) in rect.minX + rect.width * share }
    let y = { (share: CGFloat) in rect.minY + rect.height * share }
    var path = Path()
    path.move(to: CGPoint(x: x(0.30), y: y(0.12)))
    path.addLine(to: CGPoint(x: x(0.50), y: y(0.29)))
    path.addLine(to: CGPoint(x: x(0.70), y: y(0.12)))
    let bar = CGRect(x: x(0.08), y: y(0.44), width: rect.width * 0.84, height: rect.height * 0.12)
    path.addRoundedRect(in: bar, cornerSize: CGSize(width: bar.height / 2, height: bar.height / 2))
    path.move(to: CGPoint(x: x(0.30), y: y(0.88)))
    path.addLine(to: CGPoint(x: x(0.50), y: y(0.71)))
    path.addLine(to: CGPoint(x: x(0.70), y: y(0.88)))
    return path
  }
}
