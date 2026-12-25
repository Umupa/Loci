import Foundation
import LociMedia
import LociModel
import Testing

@testable import LociHost

/// What the tool model is told about an item, within the budget.
struct ChatContextTests {
  static func article(_ count: Int, at quote: String? = nil) -> ChatContext {
    ChatContext(
      title: "Tail latency", passages: (1...count).map { "Paragraph \($0) " + String(repeating: "word ", count: 40) },
      at: quote, keyPoints: [], highlights: [])
  }

  @Test func aShortTextGoesWhole() {
    let system = Self.article(5).system()

    #expect((1...5).allSatisfy { system.contains("Paragraph \($0) ") })
    #expect(!system.contains("…"))
  }

  @Test func aLongTextKeepsWhatIsAroundTheReaderWithinTheBudget() {
    let context = Self.article(400, at: "Paragraph 300 word")

    let system = context.system(budget: 6_000)

    #expect(system.count <= 6_000)
    #expect(system.contains("(The reader is here now.)\nParagraph 300 "))
    #expect(system.contains("Paragraph 299 ") && system.contains("Paragraph 301 "))
    #expect(!system.contains("Paragraph 1 ") && !system.contains("Paragraph 400 "))
    #expect(system.contains("…"))
  }

  @Test func withoutAPlaceTheTextIsKeptFromItsStart() {
    let system = Self.article(400).system(budget: 6_000)

    #expect(system.contains("Paragraph 1 "))
    #expect(!system.contains("Paragraph 200 "))
  }

  @Test func aTranscriptIsToldInStretchesWithTheirTimesAndTheReaderAtThePlayingOne() throws {
    let segments = try (0..<60).map { index in
      try Transcript.Segment(
        start: .seconds(index * 10), end: .seconds(index * 10 + 9),
        text: "Sentence \(index) " + String(repeating: "a", count: 90))
    }
    let chapter = try Outline.Chapter(start: .seconds(300), title: "Trunks")
    let point = try KeyPoint(
      place: .time(try TimeSpan(start: .seconds(61), end: .seconds(70))), title: "Elephants", reason: "The heart of it")

    let system = ChatContext(
      title: "Me at the zoo", kind: .video, segments: segments, at: .seconds(305), chapters: [chapter],
      keyPoints: [point], highlights: ["“long trunks” — remember this"]
    ).system()

    #expect(system.contains("watching the video “Me at the zoo”"))
    #expect(system.contains("[5:00] Trunks"))
    #expect(system.contains("[1:01] Elephants: The heart of it"))
    #expect(system.contains("“long trunks” — remember this"))
    #expect(system.contains("[0:00] Sentence 0 "))
    #expect(system.contains("(The reader is here now.)\n[5:00] Sentence 30 "))
  }

  @Test func earlierMessagesKeepTheNewestWithinTheBudgetAndStartWithAQuestion() {
    let said = (0..<6).map { index in
      ChatMessage(
        id: EntityID(), role: index.isMultiple(of: 2) ? .reader : .model,
        text: "\(index) " + String(repeating: "x", count: 98),
        at: TestWorld.instant)
    }

    let turns = ChatContext.turns(from: said, budget: 350)

    #expect(turns.map(\.role) == [.user, .assistant])
    #expect(turns.first?.text.hasPrefix("4 ") == true)
    #expect(turns.last?.text.hasPrefix("5 ") == true)
  }

  @Test func questionsAskedOneAfterAnotherGoAsOneTurn() {
    let said = [
      ChatMessage(id: EntityID(), role: .reader, text: "First?", at: TestWorld.instant),
      ChatMessage(id: EntityID(), role: .reader, text: "Second?", at: TestWorld.instant),
    ]

    #expect(ChatContext.turns(from: said) == [ModelTurn(.user, "First?\n\nSecond?")])
  }
}
