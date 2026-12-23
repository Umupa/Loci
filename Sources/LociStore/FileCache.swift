import Foundation
import LociModel
import Synchronization

/// Stat-validated in-memory cache for frequently read files under the store root so disk stays authoritative
/// while hot reads avoid repeated file opens and JSON decoding.
final class FileCache: Sendable {
  typealias Stamp = FolderIndex.Stamp

  struct CachedHostSettings: Sendable {
    let stamp: Stamp?
    let value: HostSettings
  }

  struct CachedModelSettings: Sendable {
    let stamp: Stamp?
    let value: ModelSettings
  }

  struct State: Sendable {
    var hostSettings: CachedHostSettings?
    var modelSettings: CachedModelSettings?
  }

  let state = Mutex(State())

  func hostSettings(at url: URL, load: () throws -> HostSettings) throws -> HostSettings {
    let path = url.path(percentEncoded: false)
    let currentStamp = Stamp.of(path)
    if let cached = state.withLock({ $0.hostSettings }), cached.stamp == currentStamp {
      return cached.value
    }
    let decoded = currentStamp == nil ? HostSettings() : try load()
    if Stamp.of(path) == currentStamp {
      state.withLock { $0.hostSettings = CachedHostSettings(stamp: currentStamp, value: decoded) }
    } else {
      state.withLock { $0.hostSettings = nil }
    }
    return decoded
  }

  func rememberHostSettings(_ value: HostSettings, at url: URL) {
    let stamp = Stamp.of(url.path(percentEncoded: false))
    state.withLock { $0.hostSettings = CachedHostSettings(stamp: stamp, value: value) }
  }

  func modelSettings(at url: URL, load: () throws -> ModelSettings) throws -> ModelSettings {
    let path = url.path(percentEncoded: false)
    let currentStamp = Stamp.of(path)
    if let cached = state.withLock({ $0.modelSettings }), cached.stamp == currentStamp {
      return cached.value
    }
    let decoded = currentStamp == nil ? ModelSettings() : try load()
    if Stamp.of(path) == currentStamp {
      state.withLock { $0.modelSettings = CachedModelSettings(stamp: currentStamp, value: decoded) }
    }
    return decoded
  }

  func rememberModelSettings(_ value: ModelSettings, at url: URL) {
    let stamp = Stamp.of(url.path(percentEncoded: false))
    state.withLock { $0.modelSettings = CachedModelSettings(stamp: stamp, value: value) }
  }
}
