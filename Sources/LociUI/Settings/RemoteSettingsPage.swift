import LociModel
import SwiftUI

/// The Macs and phones paired with this one, to remove, and adding another. With none paired, only the ways
/// to add one.
struct RemoteSettingsPage: View {
  @Environment(\.machineChoice) private var choice

  var body: some View {
    SettingsPage(symbol: Symbols.remote, title: .loci("settings.remote"), width: Size.wideSettingsWidth) {
      if let choice, !choice.roster.paired.isEmpty || !choice.roster.phones.isEmpty {
        VStack(alignment: .trailing, spacing: 6) {
          SettingsGroup(title: nil, inset: 50) {
            ForEach(Array(choice.roster.paired.enumerated()), id: \.element.id) { index, paired in
              PairedRow(
                symbol: Symbols.machine(paired.machine.model), name: paired.machine.name,
                dimmed: paired.link == .offline, first: index == 0
              ) { choice.remove(paired.id) }
            }
            ForEach(Array(choice.roster.phones.enumerated()), id: \.element.id) { index, phone in
              PairedRow(
                symbol: Symbols.phone, name: phone.name, dimmed: false,
                first: index == 0 && choice.roster.paired.isEmpty
              ) { choice.removePhone(phone.id) }
            }
          }
          addButtons.padding(.horizontal, 6).padding(.top, 2)
        }
      } else {
        VStack(spacing: 22) {
          Image(systemName: Symbols.machine(.laptop))
            .font(.system(size: 80, weight: .ultraLight))
            .foregroundStyle(Palette.inkFaint.opacity(0.7))
            .frame(width: 96, height: 96)
            .accessibilityHidden(true)
          addButtons
        }
        .frame(maxWidth: .infinity, minHeight: 560)
        .padding(.bottom, 120)
      }
    }
  }

  private var addButtons: some View {
    HStack(spacing: Spacing.xs) {
      Button {
        choice?.addMac()
      } label: {
        Text(.loci("remote.addMac"))
      }
      .buttonStyle(PushStyle())
      Button {
        choice?.addPhone()
      } label: {
        Text(.loci("remote.addPhone"))
      }
      .buttonStyle(PushStyle())
    }
  }
}

/// A paired Mac or phone: its kind's symbol and its name, and removing it on hover.
private struct PairedRow: View {
  @Environment(\.standIns) private var standIns
  let symbol: String
  let name: String
  let dimmed: Bool
  let first: Bool
  let remove: () -> Void
  @State private var hovering = false

  var body: some View {
    SettingsRow {
      HStack(spacing: 10) {
        Image(systemName: symbol)
          .font(.system(size: 14))
          .foregroundStyle(.white)
          .frame(width: Size.componentTile, height: Size.componentTile)
          .background(
            RoundedRectangle(cornerRadius: Radius.small, style: .continuous).fill(
              LinearGradient(
                colors: [Color(nsColor: NSColor(rgb: 0x8A919B)), Color(nsColor: NSColor(rgb: 0x5C636D))],
                startPoint: .top, endPoint: .bottom))
          )
        Text(verbatim: name).lineLimit(1)
      }
      .opacity(dimmed ? 0.42 : 1)
    } trailing: {
      Button(action: remove) {
        Text(.loci("remote.remove"))
      }
      .buttonStyle(PushStyle())
      .opacity(hovering || (first && standIns?.pointerOnFirstPairedMac == true) ? 1 : 0)
    }
    .contentShape(Rectangle())
    .onHover { hovering = $0 }
  }
}
