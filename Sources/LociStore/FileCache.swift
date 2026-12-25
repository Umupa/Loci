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

  struct CachedItem: Sendable {
    let stamp: Stamp
    let value: Item
  }

  struct CachedContent: Sendable {
    let stamp: Stamp
    let value: String
    let bytes: Int
  }

  struct State: Sendable {
    var hostSettings: CachedHostSettings?
    var modelSettings: CachedModelSettings?
    var items: [String: CachedItem] = [:]
    var itemOrder: [String] = []
    var contents: [String: CachedContent] = [:]
    var contentOrder: [String] = []
    var contentBytes = 0
  }

  private static let itemLimit = 2048
  private static let contentCountLimit = 48
  private static let contentByteLimit = 24 * 1024 * 1024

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

  func item(at url: URL, load: () throws -> Item) throws -> Item {
    let path = url.path(percentEncoded: false)
    guard let currentStamp = Stamp.of(path) else {
      state.withLock { _ = $0.items.removeValue(forKey: path) }
      return try load()
    }
    if let cached = state.withLock({ $0.items[path] }), cached.stamp == currentStamp {
      return cached.value
    }
    let decoded = try load()
    if Stamp.of(path) == currentStamp {
      storeItem(decoded, path: path, stamp: currentStamp)
    }
    return decoded
  }

  func rememberItem(_ value: Item, at url: URL) {
    let path = url.path(percentEncoded: false)
    guard let stamp = Stamp.of(path) else { return }
    storeItem(value, path: path, stamp: stamp)
  }

  func content(at url: URL, load: () throws -> String) throws -> String {
    let path = url.path(percentEncoded: false)
    guard let currentStamp = Stamp.of(path) else {
      removeContent(at: path)
      return try load()
    }
    if let cached = state.withLock({ $0.contents[path] }), cached.stamp == currentStamp {
      return cached.value
    }
    let text = try load()
    if Stamp.of(path) == currentStamp {
      storeContent(text, path: path, stamp: currentStamp)
    }
    return text
  }

  func rememberContent(_ value: String, at url: URL) {
    let path = url.path(percentEncoded: false)
    guard let stamp = Stamp.of(path) else { return }
    storeContent(value, path: path, stamp: stamp)
  }

  private func storeItem(_ value: Item, path: String, stamp: Stamp) {
    state.withLock {
      if $0.items[path] == nil {
        $0.itemOrder.append(path)
      }
      $0.items[path] = CachedItem(stamp: stamp, value: value)
      while $0.itemOrder.count > Self.itemLimit {
        let evicted = $0.itemOrder.removeFirst()
        $0.items.removeValue(forKey: evicted)
      }
    }
  }

  private func storeContent(_ value: String, path: String, stamp: Stamp) {
    let bytes = value.utf8.count
    guard bytes <= Self.contentByteLimit else { return }
    state.withLock {
      if let previous = $0.contents.removeValue(forKey: path) {
        $0.contentBytes -= previous.bytes
        $0.contentOrder.removeAll { $0 == path }
      }
      $0.contents[path] = CachedContent(stamp: stamp, value: value, bytes: bytes)
      $0.contentOrder.append(path)
      $0.contentBytes += bytes
      while $0.contentOrder.count > Self.contentCountLimit || $0.contentBytes > Self.contentByteLimit,
        $0.contentOrder.count > 1
      {
        let evicted = $0.contentOrder.removeFirst()
        if let removed = $0.contents.removeValue(forKey: evicted) {
          $0.contentBytes -= removed.bytes
        }
      }
    }
  }

  private func removeContent(at path: String) {
    state.withLock {
      if let removed = $0.contents.removeValue(forKey: path) {
        $0.contentBytes -= removed.bytes
        $0.contentOrder.removeAll { $0 == path }
      }
    }
  }
}
