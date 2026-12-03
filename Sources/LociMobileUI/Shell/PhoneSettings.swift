import LociGlance
import LociModel
import SwiftUI

/// The settings the companion's face opens: the companion, how the app looks on this device, and the Mac it lives
/// on with how it can be reached now.
struct PhoneSettings: View {
  @Environment(\.mac) private var mac
  @Environment(\.companionName) private var name
  @Environment(\.dismiss) private var dismiss
  @AppStorage(PhoneAppearance.key) private var appearance = PhoneAppearance.auto
  @Environment(MobileShell.self) private var shell

  var body: some View {
    ZStack(alignment: .top) {
      Backdrop()
      ScrollView {
        VStack(spacing: 22) {
          VStack(spacing: 12) {
            CompanionFace(size: 84)
            Text(verbatim: name).font(Typeface.pageTitle).foregroundStyle(Ink.ink).lineLimit(1)
          }
          .padding(.top, 8)
          section(.mobile("settings.appearance")) {
            Picker(selection: $appearance) {
              ForEach(PhoneAppearance.allCases, id: \.self) { choice in Text(choice.name).tag(choice) }
            } label: {
              Text(.mobile("settings.appearance"))
            }
            .pickerStyle(.segmented)
            .padding(14)
          }
          if let mac {
            section(.mobile("settings.mac")) {
              Button {
                shell.macOpen = true
              } label: {
                MacRow(state: mac)
              }
              .buttonStyle(.plain)
            }
          }
        }
        .padding(.horizontal, Metrics.gutter)
        .padding(.top, 64)
        .padding(.bottom, 32)
      }
      .scrollIndicators(.hidden)
      HStack {
        Spacer(minLength: 0)
        GlassCircleButton(symbol: "xmark", label: .mobile("settings.close")) { dismiss() }
      }
      .padding(.horizontal, Metrics.gutter)
      .padding(.top, 12)
    }
    .sheet(isPresented: Bindable(shell).macOpen) {
      if let mac {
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

/// The Mac the companion lives on: its kind, its name, and the mark of its route now.
private struct MacRow: View {
  let state: MacState

  var body: some View {
    HStack(spacing: 14) {
      Image(systemName: MacSymbol.of(state.machine.model))
        .font(.system(size: 22)).foregroundStyle(Ink.ink)
        .frame(width: 36)
      Text(verbatim: state.machine.name).font(Typeface.line).foregroundStyle(Ink.ink).lineLimit(1)
      Spacer(minLength: 8)
      RouteMark(route: state.link.route)
      Image(systemName: "chevron.right")
        .font(.system(size: 13, weight: .semibold))
        .foregroundStyle(Ink.inkFaint)
    }
    .padding(.horizontal, 16)
    .frame(minHeight: 60)
    .contentShape(.rect)
    .accessibilityElement(children: .combine)
  }
}
