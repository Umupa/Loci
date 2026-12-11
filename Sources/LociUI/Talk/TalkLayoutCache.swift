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

/// Pure payload-keyed LRU cache for `TalkLayout` JSON decoding so repeated renders never allocate `JSONDecoder`
/// and distinct `UserDefaults` suites can never cross-contaminate.
@MainActor
final class TalkLayoutCache {
  static let shared = TalkLayoutCache()

  private let capacity: Int
  private var entries: [Data: TalkLayout] = [:]
  private var order: [Data] = []
  private var lastData: Data?
  private var lastLayout: TalkLayout?
  private let decoder = JSONDecoder()
  private let encoder = JSONEncoder()
  private(set) var decodeCount = 0

  init(capacity: Int = 64) {
    self.capacity = max(capacity, 1)
  }

  /// Storage key for `home`'s layout preferences.
  static func key(for home: Home) -> String {
    TalkLayout.key + (home.project.map { " \($0)" } ?? "")
  }

  /// Decodes `data`, hitting the in-memory payload cache whenever identical bytes were seen or just encoded.
  func decode(_ data: Data) -> TalkLayout {
    guard !data.isEmpty else { return .standard }
    if lastData == data, let lastLayout {
      return lastLayout
    }
    if let cached = entries[data] {
      lastData = data
      lastLayout = cached
      touch(data)
      return cached
    }
    decodeCount += 1
    let layout = (try? decoder.decode(TalkLayout.self, from: data)) ?? .standard
    store(layout, for: data)
    return layout
  }

  /// Encodes `layout` and seeds the payload cache so reading back the saved bytes skips decoding.
  func encode(_ layout: TalkLayout) -> Data? {
    guard let data = try? encoder.encode(layout) else { return nil }
    store(layout, for: data)
    return data
  }

  /// Clears all cached entries.
  func reset() {
    entries.removeAll()
    order.removeAll()
    lastData = nil
    lastLayout = nil
    decodeCount = 0
  }

  private func store(_ layout: TalkLayout, for data: Data) {
    entries[data] = layout
    lastData = data
    lastLayout = layout
    touch(data)
    while order.count > capacity {
      let evicted = order.removeFirst()
      entries.removeValue(forKey: evicted)
      if lastData == evicted {
        lastData = nil
        lastLayout = nil
      }
    }
  }

  private func touch(_ data: Data) {
    if let index = order.firstIndex(of: data) {
      order.remove(at: index)
    }
    order.append(data)
  }
}
