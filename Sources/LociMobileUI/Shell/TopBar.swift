import SwiftUI

/// The bar over the pages: 「+」 for a new panel, the capsule of `tabs`, the companion's face. Beside the panels the
/// capsule leaves out 「聊天」, which is always on screen there.
struct TopBar: View {
  @Environment(MobileShell.self) private var shell
  @Environment(\.mac) private var mac
  var tabs = MobileTab.allCases

  var body: some View {
    HStack {
      GlassCircleButton(symbol: "plus", label: .mobile("panel.new")) {
        shell.tab = .home
        shell.newPanel()
      }
      .disabled(mac?.isOffline == true)
      Spacer(minLength: 0)
      TabPill(
        tabs: tabs,
        selection: Binding(get: { tabs.contains(shell.tab) ? shell.tab : .home }, set: { shell.show($0) }),
        name: \.name)
      Spacer(minLength: 0)
      CompanionFace()
    }
  }
}
