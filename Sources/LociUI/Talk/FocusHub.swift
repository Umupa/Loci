import LociModel
import SwiftUI

/// Per-conversation keyboard focus counter observed only by its `Composer`.
@MainActor
@Observable
final class FocusSlot {
  var serial = 0
}

/// Routes keyboard focus requests to one conversation's `Composer` without invalidating parent pages.
@MainActor
final class FocusHub {
  private var slots: [ConversationRef: FocusSlot] = [:]

  func slot(for conversation: ConversationRef) -> FocusSlot {
    if let existing = slots[conversation] { return existing }
    let created = FocusSlot()
    slots[conversation] = created
    return created
  }

  func request(for home: Home) {
    request(for: home.conversation)
  }

  func request(for conversation: ConversationRef) {
    slot(for: conversation).serial += 1
  }
}

extension EnvironmentValues {
  /// Per-conversation focus router provided by `CompanionPage` so focusing one home never rebuilds others.
  @Entry var focusHub: FocusHub?
}

/// Listens to one conversation's `FocusSlot` without letting `Composer.body` observe unrelated homes.
struct FocusSlotObserver: ViewModifier {
  let conversation: ConversationRef?
  let onFocus: () -> Void
  @Environment(\.focusHub) private var hub

  func body(content: Content) -> some View {
    if let conversation, let hub {
      content.modifier(ObservedFocusSlot(slot: hub.slot(for: conversation), onFocus: onFocus))
    } else {
      content
    }
  }
}

private struct ObservedFocusSlot: ViewModifier {
  let slot: FocusSlot
  let onFocus: () -> Void

  func body(content: Content) -> some View {
    content.onChange(of: slot.serial) { onFocus() }
  }
}
