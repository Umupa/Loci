import Foundation
import LociModel

/// What has been said in a conversation, up to and including the question of the turn running now. It
/// stays the same while the answer streams.
struct SaidSoFar: Equatable {
  let entries: [Conversation.Entry]
  let asked: Message?

  init(_ entries: [Conversation.Entry], turn: LiveTurn?) {
    self.entries = entries
    asked = turn?.messages.first
  }
}

/// The turn running now, keyed by what is actually visible after sentence settling and reply-hold rules so
/// mid-sentence tokens skip Markdown re-parsing completely.
struct LiveSoFar: Equatable {
  let turn: LiveTurn?
  let hold: ReplyHold
  private let visible: [VisibleMessage]

  private struct VisibleMessage: Equatable {
    let id: EntityID
    let body: Body
  }

  private enum Body: Equatable {
    case reply(String)
    case other(Message.Body)
  }

  init(_ turn: LiveTurn?, hold: ReplyHold) {
    self.turn = turn
    self.hold = hold
    guard let turn, turn.messages.count > 1 else {
      visible = []
      return
    }
    let rest = turn.messages.dropFirst()
    let lastNonSavedIndex = rest.lastIndex { message in
      if case .savedItem = message.body { false } else { true }
    }
    var projected: [VisibleMessage] = []
    projected.reserveCapacity(rest.count)
    for index in rest.indices {
      let message = rest[index]
      let isLast = index == lastNonSavedIndex
      switch message.body {
      case .reply(let text):
        if isLast, !hold.lets(message) { continue }
        let settled = ReplyText.settled(AnswerButtons.removed(from: text), streaming: isLast)
        projected.append(VisibleMessage(id: message.id, body: .reply(settled)))
      case .thinking, .tool, .notice:
        projected.append(VisibleMessage(id: message.id, body: .other(message.body)))
      default:
        projected.append(VisibleMessage(id: message.id, body: .other(message.body)))
      }
    }
    visible = projected
  }

  static func == (lhs: LiveSoFar, rhs: LiveSoFar) -> Bool {
    lhs.visible == rhs.visible && lhs.turn?.messages.first == rhs.turn?.messages.first
      && (lhs.turn == nil) == (rhs.turn == nil)
  }
}

/// Incremental cache of settled conversation rows that reuses parsed reply rows across turns so completing
/// a turn parses only the newly added reply instead of the entire conversation history.
@MainActor
final class SettledTalkRows {
  struct Snapshot {
    let rows: [TalkRow]
    let arrivals: Int
    let questions: Int
  }

  private struct CachedReply {
    let text: String
    let answer: String?
    let rows: [TalkRow]
  }

  private var last: (input: SaidSoFar, snapshot: Snapshot)?
  private var replyCache: [EntityID: CachedReply] = [:]

  func callAsFunction(_ input: SaidSoFar) -> Snapshot {
    if let last, last.input == input { return last.snapshot }
    let asked = input.asked.map { [Conversation.Entry.message($0)] } ?? []
    let layoutEntries = ConversationEntry.layout(input.entries + asked, live: false)
    var cache = replyCache
    let rows = TalkRow.rows(layoutEntries) { message, text, streaming, answer in
      if !streaming, let hit = cache[message.id], hit.text == text, hit.answer == answer {
        return hit.rows
      }
      let parts = BubbleLayout.bubbles(in: ReplyText.settled(AnswerButtons.removed(from: text), streaming: streaming))
      let built = TalkRow.rows(of: parts, in: message.id, answer: answer)
      if !streaming { cache[message.id] = CachedReply(text: text, answer: answer, rows: built) }
      return built
    }
    replyCache = cache
    let questions = input.entries.count {
      if case .message(let message) = $0, case .prompt = message.body { true } else { false }
    }
    let snapshot = Snapshot(rows: rows, arrivals: rows.count(where: \.arrives), questions: questions)
    last = (input, snapshot)
    return snapshot
  }
}

extension TalkRow {
  /// The rows of what has been said, which a streaming answer leaves as they are.
  static func settled(_ said: SaidSoFar) -> [TalkRow] {
    let asked = said.asked.map { [Conversation.Entry.message($0)] } ?? []
    return rows(ConversationEntry.layout(said.entries + asked, live: false))
  }

  /// The rows of the running turn after its question, which go on from `settled`. The reply being written
  /// shows once `hold` lets it.
  static func live(_ turn: LiveTurn?, hold: ReplyHold) -> [TalkRow] {
    guard let turn, let question = turn.messages.first, case .prompt(let prompt) = question.body else { return [] }
    let answer = turn.messages.dropFirst().map(Conversation.Entry.message)
    return rows(ConversationEntry.layout(answer, live: true, hold: hold), turn: turn, after: .asked(question, prompt))
  }

  static func live(_ said: LiveSoFar) -> [TalkRow] {
    live(said.turn, hold: said.hold)
  }
}
