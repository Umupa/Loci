import Foundation

extension LocalizedStringResource {
  /// Words of the phone's interface, from this module's strings in both languages.
  static func mobile(_ key: String.LocalizationValue) -> LocalizedStringResource {
    LocalizedStringResource(key, bundle: .atURL(Bundle.module.bundleURL))
  }
}
