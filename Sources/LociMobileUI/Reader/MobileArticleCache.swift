import Foundation
import LociModel

/// Shell-scoped bounded LRU cache of opened mobile articles, their highlights, decoded pictures, and formatted
/// attributed strings so revisiting or resizing an article renders on frame 1 without waiting for network feeds.
@MainActor
final class MobileArticleCache {
  struct RenderSignature: Equatable {
    let text: String
    let pictures: Int
    let dark: Bool
    let column: CGFloat
    let look: ReadingLook
  }

  struct Entry {
    var contentHash: ContentHash?
    var page: ItemPage?
    var notes: [Note]?
    var images: [String: PlatformImage] = [:]
    var rendered: (signature: RenderSignature, text: NSAttributedString)?
    var savedPosition: Locator?
  }

  private var entries: [EntityID: Entry] = [:]
  private var order: [EntityID] = []
  private let capacity: Int

  init(capacity: Int = 16) {
    self.capacity = capacity
  }

  func entry(for item: Item) -> Entry? {
    guard let existing = entries[item.id] else { return nil }
    if let cachedHash = existing.contentHash, let currentHash = item.contentHash, cachedHash != currentHash {
      entries.removeValue(forKey: item.id)
      order.removeAll { $0 == item.id }
      return nil
    }
    touch(item.id)
    return existing
  }

  func rememberPage(_ page: ItemPage) {
    var current = entries[page.item.id] ?? Entry(contentHash: page.item.contentHash)
    if current.contentHash != page.item.contentHash {
      current.images = [:]
      current.rendered = nil
    }
    current.contentHash = page.item.contentHash
    current.page = page
    entries[page.item.id] = current
    touch(page.item.id)
    trim()
  }

  func rememberNotes(_ notes: [Note], for item: Item) {
    var current = entries[item.id] ?? Entry(contentHash: item.contentHash)
    current.notes = notes
    entries[item.id] = current
    touch(item.id)
    trim()
  }

  func rememberImages(_ images: [String: PlatformImage], for item: Item) {
    var current = entries[item.id] ?? Entry(contentHash: item.contentHash)
    current.images.merge(images) { _, updated in updated }
    entries[item.id] = current
    touch(item.id)
    trim()
  }

  func rememberRendered(_ text: NSAttributedString, signature: RenderSignature, for item: Item) {
    var current = entries[item.id] ?? Entry(contentHash: item.contentHash)
    current.rendered = (signature, text)
    entries[item.id] = current
    touch(item.id)
    trim()
  }

  func rememberPosition(_ position: Locator?, for item: Item) {
    var current = entries[item.id] ?? Entry(contentHash: item.contentHash)
    current.savedPosition = position
    entries[item.id] = current
  }

  private func touch(_ id: EntityID) {
    if order.last == id { return }
    order.removeAll { $0 == id }
    order.append(id)
  }

  private func trim() {
    while order.count > capacity, let oldest = order.first {
      order.removeFirst()
      entries.removeValue(forKey: oldest)
    }
  }
}
