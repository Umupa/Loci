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

  /// Carries a line of a panel to the chat, quoted above the composer.
  func ask(about line: String) {
    quote = line
    makingPanel = false
    tab = .chat
    project = nil
    focusRequest += 1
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
