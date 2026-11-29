import Foundation
import LociModel
import SwiftUI

/// What the sidebar has selected.
enum Place: Codable, Hashable {
  /// The main conversation with Loci.
  case talk
  /// The companion's home page: its face, how it is, and its tabs.
  case loci
  /// The companion's home page open at its connectors, with this one lit, as a reply asked.
  case connector(ConnectorID)
  /// The companion's home page open at what this home watches for.
  case watch(Home)
  /// `nil` is every kind.
  case library(LibraryCategory?)
  /// The built-in browser, for finding things to add.
  case browser
  /// The courses Loci writes: the gallery, or the course being read.
  case courses(EntityID?)
  case settings(SettingsSection)
}

enum LibraryCategory: String, Codable, CaseIterable, Hashable {
  case video, audio, article, book

  init?(_ kind: Item.Kind) {
    switch kind {
    case .video: self = .video
    case .audio: self = .audio
    case .article, .paper: self = .article
    case .book: self = .book
    case .repository: return nil
    }
  }

  init(from decoder: any Decoder) throws {
    let container = try decoder.singleValueContainer()
    let saved = try container.decode(String.self)
    guard let category = saved == "paper" ? Self.article : Self(rawValue: saved) else {
      throw DecodingError.dataCorruptedError(in: container, debugDescription: "Unknown library category: \(saved)")
    }
    self = category
  }
}

/// The sections of settings in the sidebar.
enum SettingsSection: String, Codable, Hashable, CaseIterable {
  case general, agents, models, media, remote
}

/// A page opened on top of a place.
enum Page: Codable, Hashable {
  case item(EntityID)
  case passage(Locator)
  /// A follow page: who the person follows and their episodes.
  case follow(EntityID)

  var itemID: EntityID? {
    switch self {
    case .item(let item): item
    case .passage(let locator): locator.item
    case .follow: nil
    }
  }

  var locator: Locator? {
    if case .passage(let locator) = self { return locator }
    return nil
  }
}

extension Place {
  /// The place this one sits under, where going back from it lands when nothing led to it: the chat under the
  /// companion's home page, the gallery under a course.
  var up: Place? {
    switch self {
    case .loci, .connector, .watch: .talk
    case .courses(.some): .courses(nil)
    case .talk, .library, .browser, .courses(.none), .settings: nil
    }
  }
}

/// Where the window was before something on screen took it to another place.
struct Stop: Codable, Equatable {
  var place: Place
  var pages: [Page] = []
}

/// Where a window is and the way back, as text the system can keep across launches.
struct WindowState: Codable, Equatable {
  var place: Place = .talk
  var pages: [Page] = []
  /// The places left for this one, the latest last. Choosing a place in the sidebar starts it over.
  var trail: [Stop] = []

  init(place: Place = .talk, pages: [Page] = [], trail: [Stop] = []) {
    self.place = place
    self.pages = pages
    self.trail = trail
  }

  init(restoring text: String) {
    self = (try? JSONDecoder().decode(WindowState.self, from: Data(text.utf8))) ?? WindowState()
  }

  init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    place = try container.decode(Place.self, forKey: .place)
    pages = try container.decode([Page].self, forKey: .pages)
    trail = try container.decodeIfPresent([Stop].self, forKey: .trail) ?? []
  }

  var text: String {
    let remembered = WindowState(
      place: place, pages: Self.remembered(pages),
      trail: trail.map { Stop(place: $0.place, pages: Self.remembered($0.pages)) })
    return (try? String(decoding: JSONEncoder().encode(remembered), as: UTF8.self)) ?? ""
  }

  private static func remembered(_ pages: [Page]) -> [Page] {
    pages.compactMap { $0.itemID.map(Page.item) }
  }

  /// Drops the pages of items that no longer exist, so the window goes back to the place they were opened
  /// from, such as the library an item was deleted from, and a remembered place never opens onto a blank page.
  /// A follow page stays: it goes back by itself once the follow is gone.
  func keeping(items: Set<EntityID>) -> WindowState {
    let kept = WindowState(
      place: place, pages: Self.kept(pages, items: items),
      trail: trail.map { Stop(place: $0.place, pages: Self.kept($0.pages, items: items)) })
    return kept == self ? self : kept
  }

  private static func kept(_ pages: [Page], items: Set<EntityID>) -> [Page] {
    pages.filter { page in
      if case .follow = page { return true }
      return page.itemID.map(items.contains) == true
    }
  }

  /// Brings `item` to the front: back to its page if it is open, or on top of where the window is.
  func opening(_ item: EntityID) -> WindowState {
    guard let open = pages.lastIndex(where: { $0.itemID == item }) else {
      return opening(.item(item))
    }
    return WindowState(place: place, pages: Array(pages[...open]), trail: trail)
  }

  /// `page` opened over where the window is, so going back returns there.
  func opening(_ page: Page) -> WindowState {
    WindowState(place: place, pages: pages + [page], trail: trail)
  }

  /// `place` reached from something on screen, so going back returns to where the window is now. The place
  /// above this one is gone up to, bare, and a place already on the way back is gone back to as it was left, so
  /// the way back never runs in a circle.
  func going(to place: Place) -> WindowState {
    let earlier = trail.lastIndex { $0.place == place }
    if place == self.place.up {
      return WindowState(place: place, trail: Array(trail[..<(earlier ?? trail.endIndex)]))
    }
    if let earlier {
      return WindowState(place: place, pages: trail[earlier].pages, trail: Array(trail[..<earlier]))
    }
    guard place != self.place || !pages.isEmpty else { return self }
    let left = trail + [Stop(place: self.place, pages: pages)]
    return WindowState(place: place, trail: Array(left.suffix(Self.longestTrail)))
  }

  /// One step back: off the page on top, else to the place left for this one, else up to the place above it;
  /// `nil` where there is nowhere to go back to.
  var back: WindowState? {
    if !pages.isEmpty {
      return WindowState(place: place, pages: Array(pages.dropLast()), trail: trail)
    }
    if let last = trail.last {
      return WindowState(place: last.place, pages: last.pages, trail: Array(trail.dropLast()))
    }
    return place.up.map { WindowState(place: $0) }
  }

  /// A swipe on the chat turns between projects, so it goes back only from what is over the chat.
  var swipesBack: Bool {
    place.companion != .chat || !pages.isEmpty
  }

  /// Where choosing the companion at the top of the sidebar goes: the chat, from anywhere.
  func choosingCompanion() -> WindowState {
    WindowState(place: .talk)
  }

  /// How many places back the window remembers.
  static let longestTrail = 20
}

/// What the menu bar can ask of the frontmost window.
struct Navigator {
  let showTalk: () -> Void
  let showLibrary: () -> Void
  let showSettings: () -> Void
  let toggleSidebar: () -> Void
  /// Goes back one step; `nil` where there is nowhere to go back to.
  let goBack: (@MainActor () -> Void)?
  /// Picks a file to add; `nil` while the Mac behind the window cannot take changes.
  let addFile: (() -> Void)?
  /// Adds the link on the pasteboard; `nil` on a page that does not take links.
  let pasteLink: (() -> Void)?
}

extension FocusedValues {
  @Entry var navigator: Navigator?
}

/// Where the window was last, kept by Loci itself.
///
/// The system restores window state only when windows are kept on quit, which is off by default
/// ("Close windows when quitting an application"), so `@SceneStorage` loses the place after ⌘Q.
struct WindowMemory {
  let recall: @MainActor () -> WindowState
  let remember: @MainActor (WindowState) -> Void
  /// The project the companion's page had open last; `nil` for the chat. It stays while the window goes
  /// elsewhere, so the page opens on it again.
  var recallProject: @MainActor () -> Project.ID? = { nil }
  var rememberProject: @MainActor (Project.ID?) -> Void = { _ in }

  /// Kept in the app's preferences, one place per data folder: a convenience of the interface, not part of
  /// the user's data. A folder never opened before has nothing remembered and opens at the main conversation.
  @MainActor static func preferences(_ defaults: UserDefaults, folder: URL) -> WindowMemory {
    stored(defaults, key: key(for: folder))
  }

  /// Kept for another Mac, by its identity, so switching back to it returns to where it was.
  @MainActor static func preferences(_ defaults: UserDefaults, remote machine: some CustomStringConvertible)
    -> WindowMemory
  {
    stored(defaults, key: "lastWindow remote " + machine.description)
  }

  @MainActor private static func stored(_ defaults: UserDefaults, key: String) -> WindowMemory {
    WindowMemory(
      recall: { WindowState(restoring: defaults.string(forKey: key) ?? "") },
      remember: { defaults.set($0.text, forKey: key) },
      recallProject: { defaults.string(forKey: key + " project").flatMap(EntityID.init(canonical:)) },
      rememberProject: { defaults.set($0?.description, forKey: key + " project") })
  }

  static func key(for folder: URL) -> String {
    "lastWindow " + folder.standardizedFileURL.path(percentEncoded: false)
  }
}
