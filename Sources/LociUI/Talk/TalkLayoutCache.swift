import AppKit
import Foundation
import LociModel

/// Names the main page's own coordinates, which its lanes and panels report their frames in.
enum Board {
  static let space = "talkBoard"
  /// Escape calls a drag off, a panel's or an item's; `callsOffOnEscape` asks the keyboard this often while one
  /// lasts.
  static let escape: CGKeyCode = 53
  static let listening = Duration.milliseconds(20)
}

/// The structural slice of a `PanelColumn` needed by `TalkBoard`, omitting `readings` and `marks` so source
/// updates never re-evaluate the board or unrelated panel lanes.
struct PanelBoardContent: Equatable {
  let slots: [PanelSlot]
  let refreshing: Set<String>
}

/// Decodes and caches each home's `TalkLayout` once per serialized payload, avoiding repeated `UserDefaults`
/// reads and `JSONDecoder` allocations when SwiftUI re-instantiates `TalkScreen`.
@MainActor
final class TalkLayoutCache {
  static let shared = TalkLayoutCache()

  private struct Entry {
    let data: Data
    let layout: TalkLayout
  }

  private var entries: [String: Entry] = [:]
  private let decoder = JSONDecoder()
  private let encoder = JSONEncoder()
  private(set) var decodeCount = 0

  /// Storage key for `home`'s layout preferences.
  static func key(for home: Home) -> String {
    TalkLayout.key + (home.project.map { " \($0)" } ?? "")
  }

  /// Returns the cached layout for `key` without touching storage or decoding JSON.
  func cached(for key: String) -> TalkLayout {
    entries[key]?.layout ?? .standard
  }

  /// Decodes `data` for `key`, hitting the in-memory cache whenever the raw bytes match.
  func decode(_ data: Data, for key: String) -> TalkLayout {
    guard !data.isEmpty else {
      entries[key] = Entry(data: data, layout: .standard)
      return .standard
    }
    if let entry = entries[key], entry.data == data {
      return entry.layout
    }
    decodeCount += 1
    let layout = (try? decoder.decode(TalkLayout.self, from: data)) ?? .standard
    entries[key] = Entry(data: data, layout: layout)
    return layout
  }

  /// Encodes `layout` and updates the cache so the matching storage change skips decoding.
  func encode(_ layout: TalkLayout, for key: String) -> Data? {
    guard let data = try? encoder.encode(layout) else { return nil }
    entries[key] = Entry(data: data, layout: layout)
    return data
  }

  /// Clears all cached entries.
  func reset() {
    entries.removeAll()
    decodeCount = 0
  }
}
