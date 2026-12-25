import Foundation
import LociModel
import Testing

@testable import LociHost

/// CH-S1–CH-S5: a chat about an item with the tool model, kept with the item.
struct ChatScenarioTests {
  static let text = (["# Notes on tail latency"] + (1...6).map { "Paragraph \($0) about queueing." })
    .joined(separator: "\n\n")

  static func article(_ host: LocalHost) async throws -> Item {
    try await host.run(AddTextItem(fileName: "notes.md", text: text))
  }

  static func settled(_ host: LocalHost, _ item: EntityID) async -> ChatPage? {
    await value(host.subscribe(ItemChat(item: item))) { page in
      if case .writing = page.answer { return false }
      return page.messages.last?.role == .model || page.answer != nil
    }
  }

  @Test func theAnswerShowsAsItIsWrittenAndIsKeptWithTheQuestion() async throws {
    try await withChatHost { host, network in
      _ = try await configureModels(host)
      let item = try await Self.article(host)
      await network.held.close()

      _ = try await host.run(AskAboutItem(item: item.id, question: "  What is this about?  "))
      let writing = await value(host.subscribe(ItemChat(item: item.id))) { $0.answer == .writing("The elephants ") }
      #expect(writing?.messages.map(\.text) == ["What is this about?"])
      await network.held.open()

      let page = await Self.settled(host, item.id)
      #expect(page?.answer == nil)
      #expect(page?.messages.map(\.role) == [.reader, .model])
      #expect(page?.messages.last?.text == "The elephants have **long** trunks.")
      #expect(
        try host.store.chat(of: item.id).map(\.text) == ["What is this about?", "The elephants have **long** trunks."])
    }
  }

  @Test func theModelIsToldTheItemsTitleTextHighlightsAndWhatWasSaidBefore() async throws {
    try await withChatHost { host, network in
      _ = try await configureModels(host)
      let item = try await Self.article(host)
      let quote = try TextQuote("Paragraph 4 about queueing.")
      _ = try await host.run(
        AddNote(locator: Locator(quote, in: .item(item.id)), excerpt: "Paragraph 4 about queueing."))
      _ = try await host.run(SetWholeThought(item: item.id, thought: "Queues explain most of it"))

      _ = try await host.run(AskAboutItem(item: item.id, question: "First?"))
      _ = await Self.settled(host, item.id)
      _ = try await host.run(AskAboutItem(item: item.id, question: "Second?"))
      _ = await value(host.subscribe(ItemChat(item: item.id))) { $0.messages.count == 4 }

      let conversation = try #require(await network.conversations.last)
      let system = try #require(conversation.first)
      #expect(system[0] == "system")
      #expect(system[1].contains("“Notes on tail latency”"))
      #expect(system[1].contains("Paragraph 6 about queueing."))
      #expect(system[1].contains("“Paragraph 4 about queueing.”"))
      #expect(system[1].contains("Queues explain most of it"))
      #expect(
        Array(conversation.dropFirst()) == [
          ["user", "First?"], ["assistant", "The elephants have **long** trunks."], ["user", "Second?"],
        ])
    }
  }

  @Test func withoutAModelServiceAQuestionIsRefusedAndNothingIsKept() async throws {
    try await withChatHost { host, _ in
      let item = try await Self.article(host)

      #expect(try await host.chatPage(item.id).model == nil)
      await #expect(throws: HostError.invalidRequest("No model service is configured to chat.")) {
        try await host.run(AskAboutItem(item: item.id, question: "Anything?"))
      }
      #expect(try await host.chatPage(item.id).messages.isEmpty)
    }
  }

  @Test func aFailedAnswerSaysWhyAndTheQuestionCanBeAnsweredAgain() async throws {
    try await withChatHost { host, network in
      _ = try await configureModels(host)
      let item = try await Self.article(host)
      await network.refuse("model not found")

      _ = try await host.run(AskAboutItem(item: item.id, question: "Why?"))
      let failed = await Self.settled(host, item.id)
      guard case .failed(let reason) = failed?.answer else {
        Issue.record("the answer did not fail: \(String(describing: failed?.answer))")
        return
      }
      #expect(reason.contains("model not found"))
      #expect(failed?.messages.map(\.text) == ["Why?"])
      #expect(failed?.unanswered == true)

      await network.refuse(nil)
      _ = try await host.run(AnswerAgain(item: item.id))

      let answered = await value(host.subscribe(ItemChat(item: item.id))) { $0.messages.count == 2 }
      #expect(answered?.answer == nil)
      #expect(answered?.messages.map(\.role) == [.reader, .model])
    }
  }

  @Test func clearingTheChatForgetsItAndStopsTheAnswer() async throws {
    try await withChatHost { host, network in
      _ = try await configureModels(host)
      let item = try await Self.article(host)
      await network.held.close()
      _ = try await host.run(AskAboutItem(item: item.id, question: "Long answer?"))
      _ = await value(host.subscribe(ItemChat(item: item.id))) { $0.answer == .writing("The elephants ") }

      _ = try await host.run(ClearChat(item: item.id))
      await network.held.open()

      let page = await value(host.subscribe(ItemChat(item: item.id))) { $0.messages.isEmpty && $0.answer == nil }
      #expect(page != nil)
      #expect(try host.store.chat(of: item.id).isEmpty)
    }
  }
}
