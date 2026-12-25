import AppKit
import LociModel
import SwiftUI

/// Window-scoped in-memory LRU cache of known item metadata, opened `ItemPage` snapshots, and decoded article
/// pictures so opening a library item renders frame 1 immediately without waiting on secondary subscriptions.
@MainActor
final class ItemPageCache {
  private struct PageEntry {
    var page: ItemPage
    var images: [String: NSImage]
  }

  private var knownItems: [EntityID: Item] = [:]
  private var pages: [EntityID: PageEntry] = [:]
  private var order: [EntityID] = []
  private let capacity: Int

  init(capacity: Int = 24) {
    self.capacity = capacity
  }

  func syncItems(_ items: [Item]) {
    var next: [EntityID: Item] = Dictionary(minimumCapacity: items.count)
    for item in items {
      next[item.id] = item
      if let existing = pages[item.id] {
        if existing.page.item.contentHash != item.contentHash {
          pages.removeValue(forKey: item.id)
          order.removeAll { $0 == item.id }
        } else if existing.page.item != item {
          pages[item.id]?.page = ItemPage(
            item: item, text: existing.page.text, translatable: existing.page.translatable,
            translation: existing.page.translation, translating: existing.page.translating,
            tidying: existing.page.tidying)
        }
      }
    }
    knownItems = next
    let removed = pages.keys.filter { next[$0] == nil }
    for id in removed {
      pages.removeValue(forKey: id)
      order.removeAll { $0 == id }
    }
  }

  func item(for id: EntityID) -> Item? {
    pages[id]?.page.item ?? knownItems[id]
  }

  func page(for id: EntityID) -> ItemPage? {
    guard let entry = pages[id] else { return nil }
    touch(id)
    return entry.page
  }

  func images(for id: EntityID) -> [String: NSImage] {
    pages[id]?.images ?? [:]
  }

  func rememberPage(_ page: ItemPage) {
    knownItems[page.item.id] = page.item
    let existingImages =
      pages[page.item.id]?.page.item.contentHash == page.item.contentHash
      ? (pages[page.item.id]?.images ?? [:])
      : [:]
    pages[page.item.id] = PageEntry(page: page, images: existingImages)
    touch(page.item.id)
    trim()
  }

  func rememberImages(_ images: [String: NSImage], for id: EntityID) {
    guard pages[id] != nil else { return }
    pages[id]?.images.merge(images) { _, updated in updated }
    touch(id)
  }

  private func touch(_ id: EntityID) {
    if order.last == id { return }
    order.removeAll { $0 == id }
    order.append(id)
  }

  private func trim() {
    while order.count > capacity, let oldest = order.first {
      order.removeFirst()
      pages.removeValue(forKey: oldest)
    }
  }
}

extension EnvironmentValues {
  @Entry var itemPages: ItemPageCache?
}
