import SwiftUI

/// A page of settings: the sections side by side in its top bar, then grouped lists.
struct SettingsPage<Content: View>: View {
  /// Wider for a page with a table in it.
  var width = Size.settingsWidth
  @ViewBuilder let content: Content

  var body: some View {
    VStack(spacing: 0) {
      SettingsBar()
      ScrollView {
        VStack(alignment: .leading, spacing: 22) { content }
          .frame(maxWidth: .infinity, alignment: .leading)
          .padding(.horizontal, Spacing.xl)
          .padding(.top, Spacing.l)
          .padding(.bottom, 60)
          .frame(maxWidth: width)
          .frame(maxWidth: .infinity)
      }
    }
    .background(Palette.canvas)
  }
}

/// The sections of settings, the one shown filled in.
private struct SettingsBar: View {
  @Environment(\.settingsSection) private var section
  @Environment(\.showSettings) private var show
  @Environment(\.machineChoice) private var machineChoice
  @Environment(\.topBarLeading) private var leading

  var body: some View {
    HStack(spacing: 2) {
      ForEach(sections, id: \.self) { each in
        FilterChip(title: Self.name(of: each), chosen: each == section) { show(each) }
      }
    }
    .frame(maxWidth: .infinity)
    .padding(.horizontal, leading)
    .padding(.top, Size.topBarTop)
    .frame(height: Size.pageBar, alignment: .top)
  }

  /// Another Mac's model services are set on that Mac.
  private var sections: [SettingsSection] {
    SettingsSection.allCases.filter { $0 != .models || machineChoice?.link == nil }
  }

  private static func name(of section: SettingsSection) -> LocalizedStringResource {
    switch section {
    case .general: .loci("settings.general")
    case .models: .loci("settings.models")
    case .media: .loci("settings.media")
    case .remote: .loci("settings.remote")
    }
  }
}

/// Turns the settings to another section, in place.
struct ShowSettings {
  var action: @MainActor (SettingsSection) -> Void = { _ in }

  @MainActor func callAsFunction(_ section: SettingsSection) { action(section) }
}

extension EnvironmentValues {
  @Entry var settingsSection = SettingsSection.general
  @Entry var showSettings = ShowSettings()
}

/// A titled group of rows on a card, with thin lines between them.
struct SettingsGroup<Content: View>: View {
  /// `nil` for a list that needs no name, such as the only one on its page.
  let title: LocalizedStringResource?
  /// Where the line between rows starts: under the text, past a leading mark when rows have one.
  var inset: CGFloat = 12
  @ViewBuilder let content: Content

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      if let title {
        Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.ink).padding(.leading, 10)
      }
      VStack(spacing: 0) {
        Group(subviews: content) { rows in
          ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
            if index > 0 {
              Rectangle().fill(Palette.lineStrong).frame(height: Size.hairline).padding(.leading, inset)
            }
            row
          }
        }
      }
      .background(RoundedRectangle(cornerRadius: Radius.group, style: .continuous).fill(Palette.surface))
      .overlay {
        RoundedRectangle(cornerRadius: Radius.group, style: .continuous).strokeBorder(
          Palette.line, lineWidth: Size.hairline)
      }
      .clipShape(RoundedRectangle(cornerRadius: Radius.group, style: .continuous))
    }
  }
}

/// One row of a settings group.
struct SettingsRow<Leading: View, Trailing: View>: View {
  @ViewBuilder let leading: Leading
  @ViewBuilder let trailing: Trailing

  var body: some View {
    HStack(spacing: 10) {
      leading
      Spacer(minLength: Spacing.s)
      trailing
    }
    .font(.system(size: 13))
    .foregroundStyle(Palette.ink)
    .padding(.horizontal, 12)
    .padding(.vertical, 8)
    .frame(minHeight: 44)
  }
}

/// A push button as System Settings draws one in a row: the words on a light face with a hairline around it.
struct PushStyle: ButtonStyle {
  @Environment(\.isEnabled) private var isEnabled

  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .font(.system(size: 12.5, weight: .medium))
      .foregroundStyle(isEnabled ? Palette.ink : Palette.inkFaint)
      .padding(.horizontal, 11)
      .frame(height: 22)
      .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(isEnabled ? Palette.thumb : Palette.fill))
      .overlay {
        RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Palette.lineStrong, lineWidth: Size.hairline)
      }
      .shadow(color: .black.opacity(isEnabled ? 0.1 : 0), radius: 1, y: 1)
      .scaleEffect(configuration.isPressed ? Motion.pressScale : 1)
      .animation(Motion.quick, value: configuration.isPressed)
  }
}
