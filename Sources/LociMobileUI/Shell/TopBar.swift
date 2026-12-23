import SwiftUI

/// The bar over the library: its title on the left and the glass settings button on the right, ringed by how far
/// the playing episode has gone.
struct TopBar: View {
  @Environment(MobileShell.self) private var shell

  var body: some View {
    @Bindable var shell = shell
    HStack {
      Text(.mobile("library.title"))
        .font(.system(size: 24, weight: .semibold, design: .serif))
        .foregroundStyle(Ink.ink)
      Spacer(minLength: 0)
      GlassCircleButton(symbol: "slider.horizontal.3", label: .mobile("hub.open"), action: shell.openHub)
        .overlay { ListenRing(diameter: Metrics.chrome) }
    }
    .sheet(isPresented: $shell.hubOpen) {
      CompanionHub()
        .presentationDetents([.medium, .large])
    }
  }
}
