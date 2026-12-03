import LociGlance
import LociModel
import SwiftUI

/// The Macs the phone is paired with, in the order they were paired: tapping one shows it, its details open its
/// sheet, and the last row pairs another.
struct HubMacs: View {
  @Environment(\.mac) private var shown
  @Environment(\.macControl) private var control
  @Environment(MobileShell.self) private var shell
  let macs: [MacState]

  var body: some View {
    VStack(spacing: 0) {
      ForEach(macs, id: \.machine.id) { mac in
        HubMacRow(mac: mac, shown: mac.machine.id == shown?.machine.id) {
          control?.choose(mac.machine.id)
        } details: {
          shell.macDetails = mac.machine.id
        }
        Divider().overlay(Ink.line).padding(.leading, 66)
      }
      Button {
        control?.pairAnother()
      } label: {
        HStack(spacing: 14) {
          Image(systemName: "plus")
            .font(.system(size: 17, weight: .medium)).foregroundStyle(Ink.accentInk)
            .frame(width: 36)
          Text(.mobile("hub.pairAnother")).font(Typeface.line).foregroundStyle(Ink.accentInk)
          Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 56)
        .contentShape(.rect)
      }
      .buttonStyle(.plain)
      .disabled(control == nil)
    }
  }
}

/// One paired Mac: its kind, its name, the mark of its route now, a tick on the one shown, and its details.
private struct HubMacRow: View {
  let mac: MacState
  let shown: Bool
  let choose: () -> Void
  let details: () -> Void

  var body: some View {
    HStack(spacing: 0) {
      Button(action: choose) {
        HStack(spacing: 14) {
          Image(systemName: MacSymbol.of(mac.machine.model))
            .font(.system(size: 22)).foregroundStyle(Ink.ink)
            .frame(width: 36)
          Text(verbatim: mac.machine.name).font(Typeface.line).foregroundStyle(Ink.ink).lineLimit(1)
          Spacer(minLength: 8)
          RouteMark(route: mac.link.route)
          Image(systemName: "checkmark")
            .font(.system(size: 15, weight: .semibold)).foregroundStyle(Ink.accent)
            .opacity(shown ? 1 : 0)
            .frame(width: 22)
        }
        .padding(.leading, 16)
        .frame(minHeight: 60)
        .contentShape(.rect)
      }
      .buttonStyle(.plain)
      .accessibilityElement(children: .combine)
      .accessibilityAddTraits(shown ? .isSelected : [])
      Button(action: details) {
        Image(systemName: "info.circle")
          .font(.system(size: 19)).foregroundStyle(Ink.inkMuted)
          .frame(width: 52, height: 60)
          .contentShape(.rect)
      }
      .buttonStyle(.plain)
      .accessibilityLabel(Text(.mobile("hub.macDetails \(mac.machine.name)")))
    }
  }
}
