import LociModel
import SwiftUI

/// What the phone's frame holds across the library, the reader, the podcast player, and the device hub. State is
/// split into focused observable slices so library search edits do not invalidate overlay observers.
@MainActor
@Observable
final class MobileShell {
  @MainActor
  @Observable
  final class OverlayState {
    var reading: Opening?
    var listenRequest: Opening?
    var listenOpen = false
    var openNote: EntityID?
    var hubOpen = false
    var macDetails: MachineID?
  }

  @MainActor
  @Observable
  final class LibraryState {
    var searchRequest = 0
    var libraryQuery = ""
  }

  @ObservationIgnored let overlays = OverlayState()
  @ObservationIgnored let library = LibraryState()
  @ObservationIgnored let articleCache = MobileArticleCache()
  @ObservationIgnored let formulaCache = PhoneReadingCache()

  /// An article, paper, or book currently open for reading.
  var reading: Opening? {
    get { overlays.reading }
    set { overlays.reading = newValue }
  }

  /// The podcast last asked for, for the player to start.
  var listenRequest: Opening? {
    get { overlays.listenRequest }
    set { overlays.listenRequest = newValue }
  }

  /// Whether the podcast player is open over everything.
  var listenOpen: Bool {
    get { overlays.listenOpen }
    set { overlays.listenOpen = newValue }
  }

  /// Goes up each time the library's search should take the keyboard.
  var searchRequest: Int {
    get { library.searchRequest }
    set { library.searchRequest = newValue }
  }

  /// What the library is searched for; empty shows the shelves.
  var libraryQuery: String {
    get { library.libraryQuery }
    set { library.libraryQuery = newValue }
  }

  /// The highlight open over the article being read.
  var openNote: EntityID? {
    get { overlays.openNote }
    set { overlays.openNote = newValue }
  }

  /// Whether the device and settings hub is open over the library.
  var hubOpen: Bool {
    get { overlays.hubOpen }
    set { overlays.hubOpen = newValue }
  }

  /// The Mac whose detail sheet is up over the hub.
  var macDetails: MachineID? {
    get { overlays.macDetails }
    set { overlays.macDetails = newValue }
  }

  /// Opens an item: an article, a paper, or a book in the reader, a podcast in the player.
  func open(_ opening: Opening) {
    switch opening {
    case .read, .pdf, .page: reading = opening
    case .listen:
      listenRequest = opening
      listenOpen = true
    }
  }

  /// One step back: the player closes, otherwise the reading closes.
  func back() {
    if listenOpen {
      listenOpen = false
    } else if reading != nil {
      reading = nil
    }
  }

  /// Escape: closes the player without closing the reading behind it.
  func putAway() {
    if listenOpen { listenOpen = false }
  }

  /// Whether Escape has anything to put away.
  var canPutAway: Bool { listenOpen }

  /// Focuses the library's search field.
  func search() {
    searchRequest += 1
  }

  /// Opens the device and settings hub over the current screen.
  func openHub() {
    hubOpen = true
  }
}
