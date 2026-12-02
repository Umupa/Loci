import SwiftUI

/// The bar over the pages: 「+」 for a new panel, the capsule of `tabs`, the companion's face that opens the settings.
/// Beside the panels the capsule leaves out 「聊天」, which is always on screen there.
struct TopBar: View {
  @Environment(MobileShell.self) private var shell
  @Environment(\.mac) private var mac
  var tabs = MobileTab.allCases
  /// How far along the pages under the bar are, for the capsule's thumb to move with them.
  var progress: CGFloat?

  var body: some View {
    @Bindable var shell = shell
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
        progress: progress, name: \.name)
      Spacer(minLength: 0)
      Button(action: shell.openSettings) {
        CompanionFace().contentShape(.circle)
      }
      .buttonStyle(.plain)
      .pointerLift()
      .accessibilityLabel(Text(.mobile("settings.open")))
    }
    .sheet(isPresented: $shell.settingsOpen) {
      PhoneSettings()
        .presentationDetents([.medium, .large])
    }
  }
}
