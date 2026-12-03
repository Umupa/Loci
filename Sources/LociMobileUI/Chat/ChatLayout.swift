import Foundation
import LociModel

/// One row of the chat: a time between stretches of talk, what the person said, a reply, or a line on how a
/// turn ended.
enum ChatRow: Equatable, Identifiable {
  case when(Date)
  /// What the person said, and the pictures they sent with it; a question about a panel's line carries the line.
  case asked(EntityID, QuotedQuestion?, String, [ChatPicture] = [])
  /// A reply of the companion's, still growing while `streaming`.
  case reply(EntityID, String, streaming: Bool)
  /// A turn that was stopped or failed, or where the conversation started over.
  case aside(EntityID, Message.Body)
  /// The companion is working on an answer and has said nothing yet.
  case waiting

  var id: String {
    switch self {
    case .when(let date): "when-\(date.timeIntervalSince1970)"
    case .asked(let id, _, _, _), .reply(let id, _, _), .aside(let id, _): id.description
    case .waiting: "waiting"
    }
  }
}

/// How a conversation's messages are shown on the phone. Thinking, tools and what the agent reported along
/// the way are left out; of a turn's replies only the last shows, and while the turn runs, the one being
/// written now. A time goes above the first message and above any that comes an hour or more after the one
/// before it.
enum ChatLayout {
  static let pause: TimeInterval = 3600

  static func rows(of conversation: Conversation) -> [ChatRow] {
    let said = conversation.entries + (conversation.turn?.messages.map(Conversation.Entry.message) ?? [])
    let live = conversation.turn != nil
    let going = live ? said.lastIndex { if case .message = $0 { true } else { false } } : nil
    var rows: [ChatRow] = []
    var reply: Int?
    var last: Date?
    func stamp(_ date: Date) {
      if last.map({ date.timeIntervalSince($0) >= pause }) ?? true { rows.append(.when(date)) }
      last = date
    }
    for (index, entry) in said.enumerated() {
      guard case .message(let message) = entry else { continue }
      switch message.body {
      case .thinking, .tool, .notice, .savedItem, .savedToNote:
        continue
      case .prompt(let prompt) where prompt.purpose == .handover:
        stamp(message.at.date)
        reply = nil
        rows.append(.reply(message.id, prompt.text, streaming: false))
      case .prompt(let prompt):
        stamp(message.at.date)
        reply = nil
        rows.append(.asked(message.id, QuotedQuestion(message: prompt.text), prompt.text, prompt.pictures))
      case .reply(let text):
        if let earlier = reply { rows.remove(at: earlier) }
        stamp(message.at.date)
        reply = rows.count
        rows.append(.reply(message.id, text, streaming: index == going))
      case .told(let text):
        stamp(message.at.date)
        reply = nil
        rows.append(.reply(message.id, text, streaming: false))
      case .ended, .startedOver:
        reply = nil
        rows.append(.aside(message.id, message.body))
      }
    }
    if live, let reply, case .reply(_, _, streaming: false) = rows[reply] { rows.remove(at: reply) }
    if live, !rows.contains(where: { if case .reply(_, _, streaming: true) = $0 { true } else { false } }) {
      rows.append(.waiting)
    }
    return rows
  }

  /// What of a reply to show: all of it once it is complete, and up to the last finished sentence while it
  /// streams, so a sentence never appears half-written.
  static func settled(_ text: String, streaming: Bool) -> String {
    guard streaming else { return text }
    guard let end = text.lastIndex(where: { "。！？；\n.!?".contains($0) }) else { return "" }
    return String(text[...end])
  }
}
