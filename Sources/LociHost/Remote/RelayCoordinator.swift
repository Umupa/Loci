import Foundation
import LociModel
import LociStore

/// Coordinates persisted self-hosted relay configuration between `LocalHost` and `MachinesService` so changes made
/// through either `Host` commands or `Machines` take effect immediately without restarting Loci.
public actor RelayCoordinator {
  private let store: RelayConfigStore
  private var current: StoredRelayConfig
  private var listeners: [Int: @Sendable (StoredRelayConfig) async -> Void] = [:]
  private var nextListener = 0
  /// Initial self-hosted relay config loaded synchronously at startup.
  public nonisolated let initialConfig: StoredRelayConfig

  /// Shared process-wide coordinator used by the Mac app's system environment and `MachinesService.onThisMac`.
  public static let system = RelayCoordinator(
    store: RelayConfigStore(root: URL.applicationSupportDirectory.appending(path: DataFolder.name)))

  public init(store: RelayConfigStore) {
    self.store = store
    let loaded = store.load()
    self.current = loaded
    self.initialConfig = loaded
  }

  public func currentConfig() -> StoredRelayConfig {
    current
  }

  public func currentSettings(fallbackURL: URL? = nil) -> RelaySettings {
    if current.url != nil {
      return current.settings
    }
    return RelaySettings(url: fallbackURL, hasRegistrationKey: false)
  }

  public func apply(_ command: SetRelaySettings, fallbackURL: URL? = nil) async throws(HostError) -> StoredRelayConfig {
    let parsedURL = try RelaySettings.parseURL(command.url)
    let nextKey: String?
    if parsedURL == nil {
      nextKey = nil
    } else {
      switch command.registrationKey {
      case .keep:
        nextKey = current.registrationKey
      case .set(let provided):
        let trimmed = provided?.trimmingCharacters(in: .whitespacesAndNewlines)
        nextKey = (trimmed?.isEmpty == false) ? trimmed : nil
      }
    }
    let next = StoredRelayConfig(url: parsedURL, registrationKey: nextKey)
    do {
      try store.save(next)
    } catch {
      throw .storage(error.localizedDescription)
    }
    current = next
    let activeListeners = Array(listeners.values)
    for listener in activeListeners {
      await listener(next)
    }
    return next
  }

  /// Registers a listener notified immediately whenever the self-hosted relay configuration changes, and returns its
  /// token alongside the current configuration.
  public func watch(_ listener: @escaping @Sendable (StoredRelayConfig) async -> Void) -> (Int, StoredRelayConfig) {
    nextListener += 1
    let id = nextListener
    listeners[id] = listener
    return (id, current)
  }

  public func unwatch(_ id: Int) {
    listeners[id] = nil
  }
}
