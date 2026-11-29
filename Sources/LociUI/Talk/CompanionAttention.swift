import LociModel
import SwiftUI

extension View {
  /// Gives every view in the window how the companion is now, with whether it replied while the chat was
  /// away and how many new cards wait on the deck.
  func sharingCompanion(_ now: CompanionNow, chatShown: Bool) -> some View {
    modifier(CompanionAttention(now: now, chatShown: chatShown))
  }
}

private struct CompanionAttention: ViewModifier {
  let now: CompanionNow
  let chatShown: Bool
  @State private var reply = UnreadReply()
  @State private var cards: Feed<[NextUp]>?

  func body(content: Content) -> some View {
    var shared = now
    shared.replied = reply.unread
    shared.waiting = (cards?.value ?? []).count { $0.place == .new }
    return
      content
      .environment(\.companionNow, shared)
      .subscribing(WatchNextUps(of: .chat), into: $cards)
      .onChange(of: now.presence) { old, new in reply.presence(from: old, to: new, chatShown: chatShown) }
      .onChange(of: chatShown, initial: true) { reply.chat(shown: chatShown) }
  }
}
