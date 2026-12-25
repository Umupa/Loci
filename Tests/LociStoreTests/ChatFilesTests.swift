import Foundation
import LociModel
import Testing

@testable import LociStore

struct ChatFilesTests {
  static func message(_ seed: UInt64, _ role: ChatMessage.Role, _ text: String) -> ChatMessage {
    ChatMessage(id: Fixture.id(seed), role: role, text: text, at: Fixture.instant)
  }

  @Test func anItemWithNoChatHasNoMessages() throws {
    try withStore { store in
      let item = try MediaFilesTests.video()
      try store.addPending(item)

      #expect(try store.chat(of: item.id).isEmpty)
    }
  }

  @Test func messagesReadBackInTheOrderTheyWereSaid() throws {
    try withStore { store in
      let item = try MediaFilesTests.video()
      try store.addPending(item)
      let asked = Self.message(10, .reader, "What is this about?")
      let answered = Self.message(11, .model, "A walk through the **zoo**.\n\nWith elephants.")

      try store.append(asked, toChatOf: item.id)
      try store.append(answered, toChatOf: item.id)

      #expect(try store.chat(of: item.id) == [asked, answered])
    }
  }

  @Test func aLineCutShortDoesNotLoseTheMessagesAroundIt() throws {
    try withStore { store in
      let item = try MediaFilesTests.video()
      try store.addPending(item)
      let asked = Self.message(10, .reader, "First")
      try store.append(asked, toChatOf: item.id)
      let file = try store.itemFolder(item.id).appending(path: "chat.jsonl")
      let handle = try FileHandle(forWritingTo: file)
      try handle.seekToEnd()
      try handle.write(contentsOf: Data(#"{"id":"cut"#.utf8))
      try handle.close()
      let next = Self.message(12, .reader, "Second")

      try store.append(next, toChatOf: item.id)

      #expect(try store.chat(of: item.id) == [asked, next])
    }
  }

  @Test func clearingTheChatForgetsEveryMessage() throws {
    try withStore { store in
      let item = try MediaFilesTests.video()
      try store.addPending(item)
      try store.append(Self.message(10, .reader, "Hello"), toChatOf: item.id)

      try store.removeChat(of: item.id)
      try store.removeChat(of: item.id)

      #expect(try store.chat(of: item.id).isEmpty)
    }
  }
}
