import Foundation
import LociModel

/// `settings.json` at the top of the Loci folder: choices that belong to this host.
public struct HostSettings: Hashable, Sendable {
  /// The Whisper model recognition uses; `nil` until one is chosen.
  public var speechModel: SpeechModel?
  public var browserLogin: BrowserLogin = .none
  /// The last way something was taken in; `nil` until the first.
  public var importChoice: ImportChoice?
  /// What key points were picked with last; `nil` until they first are.
  public var keyPointChoice: KeyPointChoice?
  /// Self-hosted relay address (`wss://` or `ws://`), or `nil` when using the built-in relay.
  public var customRelayURL: URL?

  public init() {}
}

extension HostSettings: Codable {
  private enum CodingKeys: String, CodingKey {
    case speechModel, browserLogin, importChoice, keyPointChoice, customRelayURL
  }

  /// A setting that cannot be read is left unchosen rather than losing the others.
  public init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    speechModel = try? container.decodeIfPresent(SpeechModel.self, forKey: .speechModel)
    browserLogin = (try? container.decodeIfPresent(BrowserLogin.self, forKey: .browserLogin)) ?? BrowserLogin.none
    importChoice = try? container.decodeIfPresent(ImportChoice.self, forKey: .importChoice)
    keyPointChoice = try? container.decodeIfPresent(KeyPointChoice.self, forKey: .keyPointChoice)
    customRelayURL = (try? container.decodeIfPresent(String.self, forKey: .customRelayURL)).flatMap {
      try? RelaySettings.parseURL($0)
    }
  }

  public func encode(to encoder: any Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encodeIfPresent(speechModel, forKey: .speechModel)
    if browserLogin != .none { try container.encode(browserLogin, forKey: .browserLogin) }
    try container.encodeIfPresent(importChoice, forKey: .importChoice)
    try container.encodeIfPresent(keyPointChoice, forKey: .keyPointChoice)
    try container.encodeIfPresent(customRelayURL?.absoluteString, forKey: .customRelayURL)
  }
}

extension Store {
  static let settingsFile = "settings.json"

  private var settingsURL: URL { root.appending(path: Self.settingsFile) }

  public func settings() throws -> HostSettings {
    let url = settingsURL
    return try fileCache.hostSettings(at: url) {
      do {
        return try decodeJSON(HostSettings.self, at: url)
      } catch StoreError.notFound {
        return HostSettings()
      }
    }
  }

  /// Rewrites `settings.json` with the change. A file that cannot be read is replaced.
  @discardableResult
  public func changeSettings(_ change: (inout HostSettings) -> Void) throws -> HostSettings {
    let url = settingsURL
    var settings = (try? self.settings()) ?? HostSettings()
    change(&settings)
    try write(Formats.document(settings), to: url)
    fileCache.rememberHostSettings(settings, at: url)
    return settings
  }
}
