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

  init(tab: MobileTab = .home, project: Project? = nil, projectSegment: ProjectSegment = .panels) {
    self.tab = tab
    self.project = project
    self.projectSegment = projectSegment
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
