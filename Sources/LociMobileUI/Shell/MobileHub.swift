import LociModel
import SwiftUI

/// Compatibility alias kept for the feature map in `docs/features.md`.
typealias CompanionHub = MobileHub

/// What the top-right settings button opens: the episode playing, the Macs the phone is paired with, and how the
/// app looks on this device.
struct MobileHub: View {
  @Environment(\.pairedMacs) private var macs
  @Environment(\.dismiss) private var dismiss
  @Environment(\.listening) private var listening
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @AppStorage(PhoneAppearance.key) private var appearance = PhoneAppearance.auto
  @Environment(MobileShell.self) private var shell

  var body: some View {
    ZStack(alignment: .top) {
      Backdrop()
      ScrollView {
        VStack(spacing: 28) {
          if let item = listening?.item {
            NowListening(item: item, player: listening?.player) {
              listening?.stop()
            } open: {
              dismiss()
              shell.listenOpen = true
            }
            .transition(.opacity.combined(with: .move(edge: .top)))
          }
          section(.mobile("hub.macs")) {
            HubMacs(macs: macs)
          }
          section(.mobile("settings.appearance")) {
            Picker(selection: $appearance) {
              ForEach(PhoneAppearance.allCases, id: \.self) { choice in Text(choice.name).tag(choice) }
            } label: {
              Text(.mobile("settings.appearance"))
            }
            .pickerStyle(.segmented)
            .padding(14)
          }
        }
        .padding(.horizontal, Metrics.gutter)
        .padding(.top, 72)
        .padding(.bottom, 32)
        .animation(Motion.glide(reduced: reduceMotion), value: listening?.item?.id)
      }
      .scrollIndicators(.hidden)
      HStack {
        Spacer(minLength: 0)
        GlassCircleButton(symbol: "xmark", label: .mobile("hub.close")) { dismiss() }
      }
      .padding(.horizontal, Metrics.gutter)
      .padding(.top, 12)
    }
    .sheet(isPresented: Binding(get: { shell.macDetails != nil }, set: { if !$0 { shell.macDetails = nil } })) {
      if let mac = macs.first(where: { $0.machine.id == shell.macDetails }) {
        MacSheet(mac: mac)
          .presentationDetents([.height(440)])
          .presentationDragIndicator(.visible)
      }
    }
  }

  private func section(_ title: LocalizedStringResource, @ViewBuilder content: () -> some View) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      Text(title).font(Typeface.label).foregroundStyle(Ink.inkMuted).padding(.leading, 6)
      content()
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardFace(corner: Metrics.cardCorner)
    }
  }
}
