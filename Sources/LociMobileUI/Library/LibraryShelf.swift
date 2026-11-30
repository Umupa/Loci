import LociModel
import SwiftUI

/// The shelves of the library on the phone: everything, articles with papers, podcasts, books. Videos and
/// repositories stay on the Mac.
enum LibraryShelf: Hashable, CaseIterable {
  case all, articles, podcasts, books

  var name: LocalizedStringResource {
    switch self {
    case .all: .mobile("library.all")
    case .articles: .mobile("library.articles")
    case .podcasts: .mobile("library.podcasts")
    case .books: .mobile("library.books")
    }
  }

  /// Whether the phone can open the item at all.
  static func opens(_ item: Item) -> Bool {
    switch item.kind {
    case .article, .paper, .audio, .book: true
    case .video, .repository: false
    }
  }

  func holds(_ item: Item) -> Bool {
    guard Self.opens(item) else { return false }
    switch (self, item.kind) {
    case (.all, _), (.articles, .article), (.articles, .paper), (.podcasts, .audio), (.books, .book): return true
    default: return false
    }
  }

  /// The items on this shelf, in the library's order.
  func shown(_ items: [Item]) -> [Item] {
    items.filter(holds)
  }
}

/// What opening an item does on the phone: an article or a paper is read, a book is paged through, a podcast is
/// listened to; each starting `at` a place when one is given.
enum Opening: Equatable {
  case read(Item, at: Locator?)
  case page(Item, at: Locator?)
  case listen(Item, at: Locator?)

  init?(_ item: Item, at place: Locator? = nil) {
    switch item.kind {
    case .article, .paper: self = .read(item, at: place)
    case .book: self = .page(item, at: place)
    case .audio: self = .listen(item, at: place)
    case .video, .repository: return nil
    }
  }

  /// Where a search hit leads: the item it is in, at the matched words or the highlight found. A hit in a
  /// course's lesson stays on the Mac.
  init?(_ hit: SearchHit, in items: [Item]) {
    let owner: EntityID
    switch hit.target {
    case .item(let id), .note(_, on: .item(let id)): owner = id
    case .note(_, on: .lesson): return nil
    }
    guard let item = items.first(where: { $0.id == owner }) else { return nil }
    self.init(item, at: hit.locator)
  }

  var item: Item {
    switch self {
    case .read(let item, _), .page(let item, _), .listen(let item, _): item
    }
  }
}
