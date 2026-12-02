import SwiftUI

/// Light, dark, or following the system: a choice for this device, kept with its preferences.
enum PhoneAppearance: String, CaseIterable {
  case auto, light, dark

  static let key = "appearance"

  var scheme: ColorScheme? {
    switch self {
    case .auto: nil
    case .light: .light
    case .dark: .dark
    }
  }

  var name: LocalizedStringResource {
    switch self {
    case .auto: .mobile("settings.appearance.auto")
    case .light: .mobile("settings.appearance.light")
    case .dark: .mobile("settings.appearance.dark")
    }
  }
}

extension View {
  /// Applies the appearance chosen in the settings, now and whenever it changes.
  func phoneAppearance() -> some View {
    modifier(ChosenAppearance())
  }
}

private struct ChosenAppearance: ViewModifier {
  @AppStorage(PhoneAppearance.key) private var choice = PhoneAppearance.auto

  func body(content: Content) -> some View {
    content.preferredColorScheme(choice.scheme)
  }
}
