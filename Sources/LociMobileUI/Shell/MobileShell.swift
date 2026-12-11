import LociModel
import SwiftUI

/// What the phone's frame holds across its pages: the page shown, the project opened over them, and what the
/// composer is about to send. State is split into focused observable slices so mutating composer, library, or
/// overlay state does not invalidate unrelated tabs.
@MainActor
@Observable
final class MobileShell {
  @MainActor
  @Observable
  final class NavigationState {
    var tab: MobileTab
    var project: Project?
    var projectSegment: ProjectSegment
    var showsTalk = false
    var refreshRequest = 0

    init(tab: MobileTab, project: Project?, projectSegment: ProjectSegment) {
      self.tab = tab
      self.project = project
      self.projectSegment = projectSegment
    }
  }

  @MainActor
  @Observable
  final class ComposerState {
    var quote: String?
    var makingPanel = false
    var focusRequest = 0
    var passage: Passage?
  }

  @MainActor
  @Observable
  final class OverlayState {
    var deckNotice: DeckNotice?
    var reading: Opening?
    var listenRequest: Opening?
    var listenOpen = false
    var openNote: EntityID?
    var hubOpen = false
    var macDetails: MachineID?

    init(deckNotice: DeckNotice?) {
      self.deckNotice = deckNotice
    }
  }

  @MainActor
  @Observable
  final class LibraryState {
    var searchRequest = 0
    var libraryQuery = ""
  }

  @ObservationIgnored let navigation: NavigationState
  @ObservationIgnored let composer = ComposerState()
  @ObservationIgnored let overlays: OverlayState
  @ObservationIgnored let library = LibraryState()

  var tab: MobileTab {
    get { navigation.tab }
    set { navigation.tab = newValue }
  }

  /// The project page pushed over the three pages.
  var project: Project? {
    get { navigation.project }
    set { navigation.project = newValue }
  }

  /// Which half of the project page shows.
  var projectSegment: ProjectSegment {
    get { navigation.projectSegment }
    set { navigation.projectSegment = newValue }
  }

  /// A line of a panel the person asked about, shown above the composer until it is sent or dismissed.
  var quote: String? {
    get { composer.quote }
    set { composer.quote = newValue }
  }

  /// The composer is asking what the new panel should follow.
  var makingPanel: Bool {
    get { composer.makingPanel }
    set { composer.makingPanel = newValue }
  }

  /// Goes up each time the composer should take the keyboard.
  var focusRequest: Int {
    get { composer.focusRequest }
    set { composer.focusRequest = newValue }
  }

  /// What was just done to a next-up card, with a way to undo it, shown over the composer for a moment.
  var deckNotice: DeckNotice? {
    get { overlays.deckNotice }
    set { overlays.deckNotice = newValue }
  }

  /// Whether the window is wide enough for the conversation to stay beside the panels.
  var showsTalk: Bool {
    get { navigation.showsTalk }
    set { navigation.showsTalk = newValue }
  }

  /// Goes up each time the panels of the page shown should be refreshed.
  var refreshRequest: Int {
    get { navigation.refreshRequest }
    set { navigation.refreshRequest = newValue }
  }

  /// An article or a book open over the pages.
  var reading: Opening? {
    get { overlays.reading }
    set { overlays.reading = newValue }
  }

  /// The podcast last asked for, for the player to start.
  var listenRequest: Opening? {
    get { overlays.listenRequest }
    set { overlays.listenRequest = newValue }
  }

  /// Whether the player is open over everything.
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

  /// A passage of the library asked about, sent with the next message so the answer is kept with its highlight.
  var passage: Passage? {
    get { composer.passage }
    set { composer.passage = newValue }
  }

  /// Whether the companion's hub is open over the pages.
  var hubOpen: Bool {
    get { overlays.hubOpen }
    set { overlays.hubOpen = newValue }
  }

  /// The Mac whose sheet is up over the hub.
  var macDetails: MachineID? {
    get { overlays.macDetails }
    set { overlays.macDetails = newValue }
  }

  init(
    tab: MobileTab = .home, project: Project? = nil, projectSegment: ProjectSegment = .panels,
    deckNotice: DeckNotice? = nil
  ) {
    navigation = NavigationState(tab: tab, project: project, projectSegment: projectSegment)
    overlays = OverlayState(deckNotice: deckNotice)
  }

  /// Carries a line of a panel to the chat, quoted above the composer. Beside the panels the conversation is
  /// already on screen, so the page stays.
  func ask(about line: String) {
    quote = line
    passage = nil
    makingPanel = false
    tab = showsTalk ? .home : .chat
    project = nil
    focusRequest += 1
  }

  /// Turns to `tab`. Beside the panels 「聊天」 is not a page: the conversation there takes the keyboard instead.
  func show(_ tab: MobileTab) {
    project = nil
    if tab == .chat && showsTalk {
      self.tab = .home
      focusRequest += 1
    } else {
      self.tab = tab
    }
  }

  /// One step back: the player closes, the reading closes, otherwise the project page closes.
  func back() {
    if listenOpen {
      listenOpen = false
    } else if reading != nil {
      reading = nil
    } else {
      project = nil
    }
  }

  /// Escape: the player closes, otherwise the quoted line goes. It never closes a page the way going back does.
  func putAway() {
    if listenOpen {
      listenOpen = false
    } else {
      quote = nil
      passage = nil
    }
  }

  /// Whether Escape has anything to put away.
  var canPutAway: Bool { listenOpen || quote != nil || passage != nil }

  /// Opens an item: an article, a paper or a book over the pages, a podcast in the player.
  func open(_ opening: Opening) {
    switch opening {
    case .read, .pdf, .page: reading = opening
    case .listen:
      listenRequest = opening
      listenOpen = true
    }
  }

  /// Carries a passage being read to the chat, quoted above the composer; the answer is kept on the Mac with the
  /// passage's highlight, as the Mac's margin questions are.
  func ask(about passage: Passage) {
    ask(about: passage.excerpt)
    self.passage = passage
  }

  /// Turns to the library with the keyboard in its search.
  func search() {
    show(.library)
    searchRequest += 1
  }

  /// The conversation the composer and the keyboard's commands speak to: the open project's, otherwise the chat.
  var conversation: ConversationRef {
    project.map { .project($0.id) } ?? .main
  }

  /// Opens the companion's hub over the page shown, which stays.
  func openHub() {
    hubOpen = true
  }

  /// Puts the composer to asking for a new panel.
  func newPanel() {
    makingPanel = true
    quote = nil
    focusRequest += 1
  }
}

/// What the person just did to a next-up card: put it off or declined it.
struct DeckNotice: Equatable {
  let card: NextUp
  let later: Bool
}
