import SwiftUI

extension SettingsSection {
  var name: LocalizedStringResource {
    switch self {
    case .general: .loci("settings.general")
    case .models: .loci("settings.models")
    case .media: .loci("settings.media")
    case .remote: .loci("settings.remote")
    }
  }

  var symbol: String {
    switch self {
    case .general: Symbols.settings
    case .models: Symbols.models
    case .media: Symbols.media
    case .remote: Symbols.network
    }
  }

  /// The sections there are for the Mac the window shows: another Mac's model services are set on that Mac.
  static func shown(onAnotherMac: Bool) -> [SettingsSection] {
    allCases.filter { $0 != .models || !onAnotherMac }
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
  /// The sidebar is showing the sections of settings, so a page need not offer them again.
  @Entry var settingsInSidebar = true
}
