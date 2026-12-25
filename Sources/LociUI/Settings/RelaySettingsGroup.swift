import AppKit
import LociModel
import SwiftUI

private struct RelayLoadKey: Equatable {
  let shown: MachineID?
  let revision: Int
}

/// Expandable self-hosted relay configuration group in Remote Settings: shows `"Default"` or the active custom
/// relay host when collapsed, and opens monospaced address and registration key fields in place.
struct RelaySettingsGroup: View {
  @Environment(\.host) private var host
  @Environment(\.machineChoice) private var choice
  @Environment(\.changesAllowed) private var changesAllowed
  @Environment(\.standIns) private var standIns
  @State private var settings = RelaySettings()
  @State private var draft = RelayDraft()
  @State private var expanded = false
  @State private var hovering = false

  private var isLocalMac: Bool { choice?.link == nil }
  private var editable: Bool { isLocalMac || changesAllowed }

  var body: some View {
    SettingsGroup(title: nil, inset: 50) {
      VStack(alignment: .leading, spacing: 0) {
        Button {
          withAnimation(Motion.quick) { expanded.toggle() }
        } label: {
          SettingsRow {
            HStack(spacing: 10) {
              Image(systemName: "globe")
                .font(.system(size: 14))
                .foregroundStyle(.white)
                .frame(width: Size.componentTile, height: Size.componentTile)
                .background(
                  RoundedRectangle(cornerRadius: Radius.small, style: .continuous).fill(
                    LinearGradient(
                      colors: [Color(nsColor: NSColor(rgb: 0x8A919B)), Color(nsColor: NSColor(rgb: 0x5C636D))],
                      startPoint: .top, endPoint: .bottom))
                )
              Text(.loci("remote.relay")).lineLimit(1)
            }
          } trailing: {
            HStack(spacing: 8) {
              if let url = settings.url {
                Circle()
                  .fill(Palette.Active.fill)
                  .frame(width: 6, height: 6)
                Text(verbatim: url.host() ?? url.absoluteString)
                  .font(.system(size: 12.5).monospaced())
                  .foregroundStyle(Palette.ink)
                  .lineLimit(1)
              } else {
                Text(.loci("remote.relayDefault"))
                  .font(.system(size: 12.5))
                  .foregroundStyle(Palette.inkMuted)
              }
              Image(systemName: Symbols.forward)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(Palette.inkMuted)
                .rotationEffect(.degrees(expanded ? 90 : 0))
            }
          }
          .background(hovering && !expanded ? Palette.fill : .clear)
          .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }

        if expanded {
          RelayEditorFields(
            settings: $settings, draft: $draft, editable: editable, changesRemoteData: !isLocalMac,
            load: loadSettings, save: saveSettings
          )
          .padding(.leading, 50)
          .padding(.trailing, 12)
          .padding(.top, 2)
          .padding(.bottom, 14)
        }
      }
    }
    .onAppear {
      if standIns?.relayExpanded == true { expanded = true }
    }
    .task(id: RelayLoadKey(shown: choice?.shown.id, revision: choice?.relayRevision ?? 0)) {
      settings = await loadSettings()
      draft.syncAddress(from: settings)
    }
  }

  private func loadSettings() async -> RelaySettings {
    if isLocalMac, let choice {
      return await choice.relaySettings()
    }
    return (try? await host.run(ReadRelaySettings())) ?? RelaySettings()
  }

  private func saveSettings(_ command: SetRelaySettings) async throws(HostError) -> RelaySettings {
    if isLocalMac, let choice {
      return try await choice.setRelaySettings(command)
    }
    return try await host.run(command)
  }
}

/// Compact pill beneath the centered empty-state pairing actions so a self-hosted relay can be set before pairing.
struct RelaySummaryPill: View {
  @Environment(\.machineChoice) private var choice
  @State private var settings = RelaySettings()

  var body: some View {
    Button {
      choice?.configureRelay()
    } label: {
      HStack(spacing: 6) {
        Image(systemName: "globe")
          .font(.system(size: 11.5, weight: .medium))
          .foregroundStyle(settings.url == nil ? Palette.inkMuted : Palette.Active.text)
        if let url = settings.url {
          Text(verbatim: url.host() ?? url.absoluteString)
            .font(.system(size: 12).monospaced())
            .foregroundStyle(Palette.ink)
            .lineLimit(1)
        } else {
          Text(.loci("remote.relay"))
            .font(.system(size: 12.5))
            .foregroundStyle(Palette.inkMuted)
        }
      }
    }
    .buttonStyle(QuietButtonStyle())
    .task(id: RelayLoadKey(shown: choice?.shown.id, revision: choice?.relayRevision ?? 0)) {
      if let choice { settings = await choice.relaySettings() }
    }
  }
}

/// Modal glass sheet for configuring this Mac's self-hosted relay from the empty state or when built-in relay
/// configuration is absent.
struct RelaySheet: View {
  let machines: any Machines
  let returnToAdd: Bool
  let go: (RemoteSheetState?) -> Void
  @State private var settings = RelaySettings()
  @State private var draft = RelayDraft()
  @State private var saving = false

  var body: some View {
    Group {
      SheetTitle(text: Text(.loci("remote.relay")))
      VStack(alignment: .leading, spacing: 10) {
        RelayEditorFields(
          settings: $settings,
          draft: $draft,
          editable: !saving,
          changesRemoteData: false,
          load: { await machines.relaySettings() },
          save: { (command) async throws(HostError) -> RelaySettings in
            try await machines.setRelaySettings(command)
          }
        )
      }
      .padding(14)
      .background(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(Palette.surface))
      .overlay {
        RoundedRectangle(cornerRadius: Radius.card, style: .continuous).strokeBorder(
          Palette.line, lineWidth: Size.hairline)
      }
      HStack {
        Spacer(minLength: 0)
        Button(action: finish) {
          Text(.loci("remote.done"))
        }
        .buttonStyle(AmberButtonStyle())
        .disabled(saving || draft.invalidAddress)
      }
    }
    .remoteSheet(close: closeWithoutFlush)
    .task {
      settings = await machines.relaySettings()
      draft.syncAddress(from: settings)
    }
  }

  private func closeWithoutFlush() {
    if returnToAdd, machines.availability == .available {
      go(.adding)
    } else {
      go(nil)
    }
  }

  private func finish() {
    guard !saving, !draft.invalidAddress else { return }
    if let pending = draft.pendingCommand(comparedTo: settings) {
      saving = true
      Task {
        _ = try? await machines.setRelaySettings(pending)
        saving = false
        closeWithoutFlush()
      }
    } else {
      closeWithoutFlush()
    }
  }
}

private struct RelayDraft {
  var address = ""
  var key = ""
  var keyEdited = false

  var trimmedAddress: String {
    address.trimmingCharacters(in: .whitespacesAndNewlines)
  }

  var invalidAddress: Bool {
    guard !trimmedAddress.isEmpty else { return false }
    return (try? RelaySettings.parseURL(trimmedAddress)) == nil
  }

  mutating func syncAddress(from settings: RelaySettings) {
    address = settings.url?.absoluteString ?? ""
  }

  func pendingCommand(comparedTo settings: RelaySettings) -> SetRelaySettings? {
    guard !invalidAddress else { return nil }
    let currentURL = settings.url?.absoluteString ?? ""
    let addressChanged = trimmedAddress != currentURL
    guard addressChanged || keyEdited else { return nil }
    let targetURL: String? = trimmedAddress.isEmpty ? nil : trimmedAddress
    let typedKey = key.trimmingCharacters(in: .whitespacesAndNewlines)
    let keyChange: SetRelaySettings.KeyChange =
      keyEdited
      ? .set(typedKey.isEmpty ? nil : typedKey)
      : (targetURL == nil ? .set(nil) : .keep)
    return SetRelaySettings(url: targetURL, registrationKey: keyChange)
  }
}

/// Shared monospaced URL and secret key fields for self-hosted relay configuration.
private struct RelayEditorFields: View {
  @Binding var settings: RelaySettings
  @Binding var draft: RelayDraft
  let editable: Bool
  let changesRemoteData: Bool
  let load: () async -> RelaySettings
  let save: (SetRelaySettings) async throws(HostError) -> RelaySettings
  @State private var keyShown = false
  @State private var keyTicks = 0
  @FocusState private var focus: Field?

  private enum Field: Hashable { case address, key }

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      line(.loci("remote.relayAddress")) {
        HStack(spacing: 6) {
          TextField(text: $draft.address, prompt: Text(verbatim: "wss://")) {
            Text(.loci("remote.relayAddress"))
          }
          .textFieldStyle(.plain)
          .font(.system(size: 12.5).monospaced())
          .disabled(!editable)
          .focused($focus, equals: .address)
          .onSubmit { commit(.address) }
          .modifier(FieldFace(focused: focus == .address, invalid: draft.invalidAddress))
          if settings.url != nil || !draft.trimmedAddress.isEmpty {
            Button {
              resetToDefault()
            } label: {
              Text(.loci("remote.useDefaultRelay"))
            }
            .buttonStyle(PushStyle())
            .disabled(!editable)
            .changesData(changesRemoteData)
            .fixedSize()
          }
        }
      }
      line(.loci("remote.relayKey")) {
        HStack(spacing: 6) {
          Group {
            if keyShown {
              TextField(
                text: $draft.key,
                prompt: Text(verbatim: settings.hasRegistrationKey ? "••••••••••••" : "")
              ) {
                Text(.loci("remote.relayKey"))
              }
            } else {
              SecureField(
                text: $draft.key,
                prompt: Text(verbatim: settings.hasRegistrationKey ? "••••••••••••" : "")
              ) {
                Text(.loci("remote.relayKey"))
              }
            }
          }
          .textFieldStyle(.plain)
          .font(.system(size: 12.5).monospaced())
          .disabled(!editable)
          .focused($focus, equals: .key)
          .onChange(of: draft.key) { _, _ in draft.keyEdited = true }
          .onSubmit { commit(.key) }
          if settings.hasRegistrationKey, draft.key.isEmpty {
            Image(systemName: Symbols.saved)
              .font(.system(size: 13))
              .foregroundStyle(Palette.ready)
              .symbolEffect(.bounce, value: keyTicks)
              .transition(.scale.combined(with: .opacity))
              .accessibilityLabel(Text(.loci("models.keySaved")))
          }
          Button {
            keyShown.toggle()
          } label: {
            Image(systemName: keyShown ? Symbols.conceal : Symbols.reveal)
              .font(.system(size: 12))
              .foregroundStyle(Palette.inkMuted)
              .frame(width: 24, height: 24)
              .contentShape(Rectangle())
          }
          .buttonStyle(PressStyle())
          .help(Text(keyShown ? .loci("models.hideKey") : .loci("models.showKey")))
          .accessibilityLabel(Text(keyShown ? .loci("models.hideKey") : .loci("models.showKey")))
        }
        .modifier(FieldFace(focused: focus == .key, invalid: false))
      }
    }
    .onChange(of: settings.url) { _, updated in
      if focus != .address { draft.address = updated?.absoluteString ?? "" }
    }
    .onChange(of: focus) { left, _ in
      if let left { commit(left) }
    }
  }

  private func line<Content: View>(
    _ label: LocalizedStringResource, @ViewBuilder content: () -> Content
  ) -> some View {
    HStack(alignment: .top, spacing: 10) {
      Text(label)
        .font(.system(size: 12.5))
        .foregroundStyle(Palette.inkMuted)
        .frame(width: 64, height: 30, alignment: .leading)
      content()
    }
  }

  private func commit(_ field: Field) {
    guard editable, let pending = draft.pendingCommand(comparedTo: settings) else { return }
    apply(pending)
  }

  private func resetToDefault() {
    guard editable else { return }
    draft = RelayDraft()
    keyShown = false
    apply(SetRelaySettings(url: nil, registrationKey: .set(nil)))
  }

  private func apply(_ command: SetRelaySettings) {
    Task {
      guard let updated = try? await save(command) else {
        settings = await load()
        draft.syncAddress(from: settings)
        return
      }
      settings = updated
      draft.syncAddress(from: updated)
      if case .set = command.registrationKey {
        draft.key = ""
        draft.keyEdited = false
        keyShown = false
        if updated.hasRegistrationKey { keyTicks += 1 }
      }
    }
  }
}
