import SwiftUI

/// The bar over the three pages: 「+」 for a new panel, the capsule of tabs, the companion's face.
struct TopBar: View {
  @Environment(MobileShell.self) private var shell
  @Environment(\.mac) private var mac

  var body: some View {
    @Bindable var shell = shell
    HStack {
      GlassCircleButton(symbol: "plus", label: .mobile("panel.new")) {
        shell.tab = .home
        shell.newPanel()
      }
      .disabled(mac?.isOffline == true)
      Spacer(minLength: 0)
      TabPill(tabs: MobileTab.allCases, selection: $shell.tab, name: \.name)
      Spacer(minLength: 0)
      CompanionFace()
    }
  }
}
