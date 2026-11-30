import SwiftUI

/// The four pages the phone swipes between.
public enum MobileTab: Hashable, CaseIterable, Sendable {
  /// The deck of next-up cards and the chat's panels.
  case home
  /// The main conversation.
  case chat
  /// The Mac's library, searched and read here.
  case library
  case projects

  var name: LocalizedStringResource {
    switch self {
    case .home: .mobile("tab.home")
    case .chat: .mobile("tab.chat")
    case .library: .mobile("tab.library")
    case .projects: .mobile("tab.projects")
    }
  }
}
