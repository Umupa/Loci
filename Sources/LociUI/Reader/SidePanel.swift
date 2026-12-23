import SwiftUI

/// Whether an item's page opens with its side panel shown. It starts closed, opens from the button at the top
/// right, and every item's page then opens as the last one was left.
enum SidePanelMemory {
  static let key = "itemPanelShown"
  static let shownAtFirst = false
}

/// The side panel at the trailing side of something to read: beside it while the text keeps room to be read, and
/// otherwise laid over it from the edge. Folded away, a button in the top corner brings it back. Once opened,
/// the panel stays mounted across close/reopen and narrow/wide shifts while the reader width settles in one pass.
struct SidePanel<Main: View, Panel: View>: View {
  let open: Bool
  let beside: Bool
  let width: CGFloat
  let expand: () -> Void
  @ViewBuilder let main: () -> Main
  @ViewBuilder let panel: () -> Panel
  @State private var mounted = false

  var body: some View {
    ZStack(alignment: .trailing) {
      main()
        .padding(.trailing, open && beside ? width : 0)
        .transaction { $0.animation = nil }
      if mounted || open {
        panel()
          .frame(width: width)
          .background(Palette.canvas)
          .overlay(alignment: .leading) {
            Rectangle().fill(Palette.lineStrong).frame(width: Size.hairline).opacity(open && !beside ? 1 : 0)
          }
          .shadow(color: Palette.warmShadow.opacity(open && !beside ? 0.22 : 0), radius: 24, x: -10)
          .offset(x: open ? 0 : width)
          .opacity(open ? 1 : 0)
          .allowsHitTesting(open)
          .accessibilityHidden(!open)
      }
    }
    .clipped()
    .overlay(alignment: .topTrailing) {
      if !open {
        PanelButton(title: .loci("panel.expand"), action: expand)
          .glassEffect(.regular, in: .capsule)
          .padding(.top, Size.topBarTop)
          .padding(.trailing, Spacing.s)
      }
    }
    .onChange(of: open, initial: true) { _, isOpen in
      if isOpen, !mounted { mounted = true }
    }
  }
}
