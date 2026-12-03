import Foundation
import LociModel
import Testing

@testable import LociMobileUI

struct ChatLayoutTests {
  private let start = Date(timeIntervalSince1970: 1_800_000_000)

  private func message(_ body: Message.Body, after seconds: TimeInterval = 0) -> Message {
    Message(id: EntityID(), at: Timestamp(start.addingTimeInterval(seconds)), body: body)
  }

  private func said(_ text: String, after seconds: TimeInterval = 0) -> Conversation.Entry {
    .message(message(.prompt(Prompt(text: text, purpose: .chat)), after: seconds))
  }

  private func replied(_ text: String, after seconds: TimeInterval = 0) -> Conversation.Entry {
    .message(message(.reply(text), after: seconds))
  }

  private func shown(_ rows: [ChatRow]) -> [String] {
    rows.compactMap { row in
      switch row {
      case .when: "when"
      case .asked(_, _, let text, _): "you: \(text)"
      case .reply(_, let text, let streaming): streaming ? "loci…: \(text)" : "loci: \(text)"
      case .aside: "aside"
      case .waiting: "waiting"
      }
    }
  }

  @Test func aQuestionAboutAPanelLineShowsTheLineAboveTheQuestion() throws {
    let message = QuotedQuestion(quote: "红利低波 1.284 +1.12%", question: "为什么跑赢？").message
    let rows = ChatLayout.rows(of: Conversation(ref: .main, entries: [said(message)], turn: nil))
    guard case .asked(_, let quoted, _, _) = try #require(rows.last) else {
      Issue.record("the question is not shown as asked")
      return
    }
    #expect(quoted == QuotedQuestion(quote: "红利低波 1.284 +1.12%", question: "为什么跑赢？"))
  }

  @Test func aReplyBeingWrittenFollowsWhatWasAlreadySaid() {
    let turn = LiveTurn(
      startedAt: Timestamp(start),
      messages: [message(.prompt(Prompt(text: "再说说", purpose: .chat)), after: 60), message(.reply("先看"), after: 61)])
    let conversation = Conversation(ref: .main, entries: [said("早"), replied("早。")], turn: turn)
    #expect(shown(ChatLayout.rows(of: conversation)) == ["when", "you: 早", "loci: 早。", "you: 再说说", "loci…: 先看"])
  }

  @Test func ofATurnsRepliesOnlyTheLastShows() {
    let conversation = Conversation(
      ref: .main, entries: [said("查一下"), replied("我先看看"), .message(message(.tool(tool))), replied("查到了")], turn: nil)
    #expect(shown(ChatLayout.rows(of: conversation)) == ["when", "you: 查一下", "loci: 查到了"])
  }

  @Test func theCompanionWorkingWithNothingSaidYetShowsItIsAnswering() {
    let turn = LiveTurn(startedAt: Timestamp(start), messages: [message(.prompt(Prompt(text: "在吗", purpose: .chat)))])
    #expect(
      shown(ChatLayout.rows(of: Conversation(ref: .main, entries: [], turn: turn))) == ["when", "you: 在吗", "waiting"])
  }

  @Test func talkAnHourAfterTheLastMessageGetsItsOwnTime() {
    let conversation = Conversation(
      ref: .main, entries: [said("早"), replied("早。", after: 5), said("下午好", after: 3 * 3600)], turn: nil)
    #expect(shown(ChatLayout.rows(of: conversation)) == ["when", "you: 早", "loci: 早。", "when", "you: 下午好"])
  }

  @Test func aStreamingReplyShowsOnlyItsFinishedSentences() {
    #expect(ChatLayout.settled("先看恢复时的顺序。快照里记的是旧的", streaming: true) == "先看恢复时的顺序。")
    #expect(ChatLayout.settled("先看恢复时的顺序。快照里记的是旧的", streaming: false) == "先看恢复时的顺序。快照里记的是旧的")
  }

  private var tool: ToolActivity {
    ToolActivity(id: "1", name: "bash", kind: .execute, subject: "ls", output: "", state: .succeeded)
  }
}
