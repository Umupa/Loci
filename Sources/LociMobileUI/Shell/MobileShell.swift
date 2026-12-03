import LociModel
import SwiftUI

/// What the phone's frame holds across its pages: the page shown, the project opened over them, and what the
/// composer is about to send.
@MainActor
@Observable
final class MobileShell {
  var tab: MobileTab = .home
  /// The project page pushed over the three pages.
  var project: Project?
  /// Which half of the project page shows.
  var projectSegment: ProjectSegment = .panels
  /// A line of a panel the person asked about, shown above the composer until it is sent or dismissed.
  var quote: String?
  /// The composer is asking what the new panel should follow.
  var makingPanel = false
  /// Goes up each time the composer should take the keyboard.
  var focusRequest = 0
  /// The panel opened full screen, growing out of its card.
  var expanded: ExpandedPanel?
  /// What was just done to a next-up card, with a way to undo it, shown over the composer for a moment.
  var deckNotice: DeckNotice?
  /// Whether the window is wide enough for the conversation to stay beside the panels.
  var showsTalk = false
  /// Goes up each time the panels of the page shown should be refreshed.
  var refreshRequest = 0
  /// Goes up each time the panel open full screen should shrink back into its card.
  var closeRequest = 0
  /// An article or a book open over the pages.
  var reading: Opening?
  /// The podcast last asked for, for the player to start.
  var listenRequest: Opening?
  /// Whether the player is open over everything.
  var listenOpen = false
  /// Goes up each time the library's search should take the keyboard.
  var searchRequest = 0
  /// What the library is searched for; empty shows the shelves.
  var libraryQuery = ""
  /// The highlight open over the article being read.
  var openNote: EntityID?
  /// A passage of the library asked about, sent with the next message so the answer is kept with its highlight.
  var passage: Passage?
  /// Whether the settings are open over the pages.
  var settingsOpen = false
  /// The Mac's sheet is up over the settings.
  var macOpen = false

  init(
    tab: MobileTab = .home, project: Project? = nil, projectSegment: ProjectSegment = .panels,
    expanded: ExpandedPanel? = nil, deckNotice: DeckNotice? = nil
  ) {
    self.tab = tab
    self.project = project
    self.projectSegment = projectSegment
    self.expanded = expanded
    self.deckNotice = deckNotice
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
    expanded = nil
    project = nil
    if tab == .chat && showsTalk {
      self.tab = .home
      focusRequest += 1
    } else {
      self.tab = tab
    }
  }

  /// One step back: the panel open full screen shrinks into its card, the player closes, the reading closes,
  /// otherwise the project page closes.
  func back() {
    if expanded != nil {
      closeRequest += 1
    } else if listenOpen {
      listenOpen = false
    } else if reading != nil {
      reading = nil
    } else {
      project = nil
    }
  }

  /// Escape: the panel open full screen shrinks into its card, the player closes, otherwise the quoted line goes.
  /// It never closes a page the way going back does.
  func putAway() {
    if expanded != nil {
      closeRequest += 1
    } else if listenOpen {
      listenOpen = false
    } else {
      quote = nil
      passage = nil
    }
  }

  /// Whether Escape has anything to put away.
  var canPutAway: Bool { expanded != nil || listenOpen || quote != nil || passage != nil }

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

  /// Opens the settings over the page shown, which stays.
  func openSettings() {
    settingsOpen = true
  }

  /// Puts the composer to asking for a new panel.
  func newPanel() {
    makingPanel = true
    quote = nil
    focusRequest += 1
  }
}

/// A panel opened full screen: which panel, on which page's column it was found, and where its card was on the
/// screen, for the sheet to grow out of and shrink back into.
struct ExpandedPanel: Equatable {
  let ref: PanelRef
  /// How the column names it, to find it again as the column changes.
  let key: String
  /// The home whose column showed the card.
  let page: Home
  /// The panel as the card showed it, until the column gives it again.
  let panel: Panel
  let card: CGRect
}

/// What the person just did to a next-up card: put it off or declined it.
struct DeckNotice: Equatable {
  let card: NextUp
  let later: Bool
}
