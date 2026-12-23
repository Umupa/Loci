import LociModel
import SwiftUI

extension ContentRef {
  /// The item this is.
  var item: EntityID {
    switch self {
    case .item(let item): item
    }
  }
}

extension Page {
  init(_ content: ContentRef) {
    self = .item(content.item)
  }
}

/// Opens a page on top of the current place, as following a link does.
struct OpenPage {
  let action: (Page) -> Void

  func callAsFunction(_ page: Page) {
    action(page)
  }

  @MainActor func follow(_ locator: Locator, in content: ContentRef, reveal: @MainActor (Locator) -> Void) {
    if locator.content == content {
      reveal(locator)
    } else {
      action(.passage(locator))
    }
  }

  @MainActor func follow(_ url: URL, in content: ContentRef, reveal: @MainActor (Locator) -> Void)
    -> OpenURLAction.Result
  {
    guard url.scheme?.lowercased() == "loci" else { return .systemAction }
    guard let locator = Locator(url.absoluteString) else { return .discarded }
    follow(locator, in: content, reveal: reveal)
    return .handled
  }
}

/// Goes to a place in the sidebar, as a fix for stopped work does.
struct OpenPlace {
  let action: (Place) -> Void

  func callAsFunction(_ place: Place) {
    action(place)
  }
}

extension EnvironmentValues {
  @Entry var openPage = OpenPage { _ in }
  @Entry var openPlace = OpenPlace { _ in }
}
