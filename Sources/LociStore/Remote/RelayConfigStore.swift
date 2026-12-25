import Foundation
import LociModel
import Synchronization

/// Self-hosted relay address and optional registration key persisted in an owner-only (`0o600`) file.
public struct StoredRelayConfig: Hashable, Codable, Sendable {
  public var url: URL?
  public var registrationKey: String?

  public init(url: URL? = nil, registrationKey: String? = nil) {
    self.url = url
    self.registrationKey = registrationKey
  }

  public var settings: RelaySettings {
    RelaySettings(
      url: url,
      hasRegistrationKey: url != nil && !(registrationKey?.isEmpty ?? true))
  }
}

/// Persists `StoredRelayConfig` with owner-only permissions beside the machine roster or secrets folder.
public struct RelayConfigStore: Sendable {
  public let root: URL

  public init(root: URL) {
    self.root = root
  }

  var file: URL { root.appending(path: "relay-config.json") }

  public func load() -> StoredRelayConfig {
    guard let data = try? Data(contentsOf: file),
      var decoded = try? JSONDecoder().decode(StoredRelayConfig.self, from: data)
    else { return StoredRelayConfig() }
    if let rawURL = decoded.url?.absoluteString {
      decoded.url = try? RelaySettings.parseURL(rawURL)
    }
    if decoded.url == nil {
      decoded.registrationKey = nil
    }
    return decoded
  }

  public func save(_ config: StoredRelayConfig) throws {
    let manager = FileManager.default
    let cleanedKey = config.registrationKey?.trimmingCharacters(in: .whitespacesAndNewlines)
    let normalizedKey = (cleanedKey?.isEmpty == false && config.url != nil) ? cleanedKey : nil
    let normalized = StoredRelayConfig(url: config.url, registrationKey: normalizedKey)
    if normalized.url == nil {
      if manager.fileExists(atPath: file.path(percentEncoded: false)) {
        try manager.removeItem(at: file)
      }
      return
    }
    try manager.createDirectory(at: root, withIntermediateDirectories: true)
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    let data = try encoder.encode(normalized)
    try data.write(to: file, options: .atomic)
    try? manager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path(percentEncoded: false))
  }
}

/// Thread-safe box exposing `MachinesService.availability` synchronously while the actor updates it on hot-switch.
public final class RelayAvailabilityBox: Sendable {
  private let state: Mutex<RemoteAvailability>

  public init(_ initial: RemoteAvailability) {
    state = Mutex(initial)
  }

  public var current: RemoteAvailability {
    state.withLock { $0 }
  }

  @discardableResult
  public func set(_ availability: RemoteAvailability) -> Bool {
    state.withLock { current in
      guard current != availability else { return false }
      current = availability
      return true
    }
  }
}
