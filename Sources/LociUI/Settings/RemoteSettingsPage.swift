import LociModel
import SwiftUI

/// The Macs and phones paired with this one: the network map over the list, how each is reached, choosing how
/// another Mac may be reached, removing one, and adding another. With none paired, only the ways to add one.
struct RemoteSettingsPage: View {
  @Environment(\.machineChoice) private var choice
  @Environment(\.standIns) private var standIns
  @State private var hovered: Peer?

  var body: some View {
    SettingsPage(width: Size.wideSettingsWidth) {
      if let choice, !choice.roster.paired.isEmpty || !choice.roster.phones.isEmpty {
        VStack(alignment: .trailing, spacing: 6) {
          NetworkMap(layout: NetworkLayout(choice.roster), this: choice.roster.this, hovered: $hovered)
            .padding(.bottom, 4)
          SettingsGroup(title: nil, inset: 50) {
            ForEach(choice.roster.paired) { paired in
              PairedRow(
                symbol: Symbols.machine(paired.machine.model), name: paired.machine.name, route: paired.link.route,
                reach: Binding(get: { paired.reach }, set: { choice.setReach($0, paired.id) }),
                hovered: $hovered, peer: .mac(paired.id)
              ) { choice.remove(paired.id) }
            }
            ForEach(choice.roster.phones) { phone in
              PairedRow(
                symbol: Symbols.phone, name: phone.name, route: phone.route, reach: nil, hovered: $hovered,
                peer: .phone(phone.id)
              ) { choice.removePhone(phone.id) }
            }
          }
          addButtons.padding(.horizontal, 6).padding(.top, 2)
          RelaySettingsGroup()
            .padding(.top, 10)
        }
        .onAppear {
          if standIns?.pointerOnFirstPairedMac == true, let first = choice.roster.paired.first {
            hovered = .mac(first.id)
          }
        }
      } else {
        VStack(spacing: 22) {
          Image(systemName: Symbols.machine(.laptop))
            .font(.system(size: 80, weight: .ultraLight))
            .foregroundStyle(Palette.inkFaint.opacity(0.7))
            .frame(width: 96, height: 96)
            .accessibilityHidden(true)
          addButtons
          RelaySummaryPill()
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

/// A paired Mac or phone: its kind's symbol and its name, the mark of its route, for another Mac how it may be
/// reached, and removing it on hover. Faded while it cannot be reached.
private struct PairedRow: View {
  let symbol: String
  let name: String
  let route: Route?
  /// `nil` for a phone, which chooses for itself.
  let reach: Binding<Reach>?
  @Binding var hovered: Peer?
  let peer: Peer
  let remove: () -> Void
  @State private var confirmingRemove = false

  /// The column of the choice, wider than its pop-up in either language, so the route marks of every row line up.
  static let reachWidth: CGFloat = 184

  var body: some View {
    let lit = hovered == peer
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
      .opacity(route == nil ? 0.58 : 1)
    } trailing: {
      HStack(spacing: Spacing.s) {
        RouteMark(route: route)
        ZStack(alignment: .trailing) {
          Color.clear.frame(width: Self.reachWidth, height: 1)
          if let reach {
            PopupPicker(
              selection: reach,
              options: [
                (Reach.automatic, Text(.loci("remote.reachAutomatic"))),
                (Reach.localOnly, Text(.loci("remote.reachLocalOnly"))),
              ])
          }
        }
        .frame(width: Self.reachWidth, alignment: .trailing)
        Button {
          confirmingRemove = true
        } label: {
          Text(.loci("remote.remove"))
        }
        .buttonStyle(PushStyle())
        .opacity(lit ? 1 : 0.65)
      }
      .fixedSize()
    }
    .background(lit ? Palette.fill : .clear)
    .contentShape(Rectangle())
    .onHover { inside in
      if inside { hovered = peer } else if hovered == peer { hovered = nil }
    }
    .confirmationDialog(Text(.loci("remote.removeConfirm \(name)")), isPresented: $confirmingRemove) {
      Button(.loci("remote.remove"), role: .destructive, action: remove)
      Button(.loci("dialog.cancel"), role: .cancel) {}
    }
  }
}
