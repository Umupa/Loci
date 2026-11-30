import SwiftUI

/// The three pages the phone swipes between.
public enum MobileTab: Hashable, CaseIterable, Sendable {
  /// The deck of next-up cards and the chat's panels.
  case home
  /// The main conversation.
  case chat
  case projects

  var name: LocalizedStringResource {
    switch self {
    case .home: .mobile("tab.home")
    case .chat: .mobile("tab.chat")
    case .projects: .mobile("tab.projects")
    }
  }
}
