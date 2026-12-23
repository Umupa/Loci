import Foundation
import LociModel
import Synchronization
import Testing

@testable import LociHost

/// L-S12, the data: writes a transcript's translation and chapters.
struct TranscriptAgentTests {
  /// Replies in turn, the last one again once they run out.
  final class Replies: Sendable {
    private let queue: Mutex<[String]>

    init(_ replies: [String]) {
      queue = Mutex(replies)
    }

    func next() -> String {
      queue.withLock { $0.count > 1 ? $0.removeFirst() : ($0.first ?? "") }
    }
  }

  static func transcript(_ count: Int) throws -> Transcript {
    try Transcript(
      language: "en", origin: .platform,
      segments: (0..<count).map { index in
        try Transcript.Segment(start: .seconds(index * 2), end: .seconds(index * 2 + 2), text: "Line \(index).")
      })
  }

  static func writer(_ spy: KeyPointWriterTests.Spy) -> TranscriptWriting {
    TranscriptWriting(parallelism: 1, author: "agent") { prompt in
      spy.ask(prompt)
    }
  }

  static func lines(_ count: Int) -> [String] {
    (0..<count).map { "Line \($0)." }
  }

  /// Translates by echoing each line of the prompt's JSON with a mark.
  static var translator: KeyPointWriterTests.Spy {
    KeyPointWriterTests.Spy { prompt in
      let lines = prompt.matches(of: /"(Line \d+\.)"/).map { "\"译 \($0.output.1)\"" }
      return "Here you go:\n```json\n{\"lines\": [\(lines.joined(separator: ", "))]}\n```"
    }
  }

  @Test func aTranslationHasOneLinePerSentenceInOrder() async throws {
    let spy = Self.translator
    let lines = try await Self.writer(spy).translate(lines: Self.lines(3), into: "zh-Hans")

    #expect(lines == ["译 Line 0.", "译 Line 1.", "译 Line 2."])
  }

  @Test func anAnswerWithALineMissingIsAskedForAgain() async throws {
    let replies = Replies([#"{"lines": ["一"]}"#, #"{"lines": ["一", "二"]}"#])
    let spy = KeyPointWriterTests.Spy { _ in replies.next() }

    let lines = try await Self.writer(spy).translate(lines: Self.lines(2), into: "zh-Hans")

    #expect(lines == ["一", "二"])
    #expect(spy.prompts.count == 2)
  }

  @Test func twoAnswersThatDoNotFitFailSayingWhy() async throws {
    let spy = KeyPointWriterTests.Spy { _ in #"{"lines": ["一"]}"# }

    await #expect(throws: HostError.invalidRequest("The agent's answer could not be used: 1 lines came back for 2")) {
      try await Self.writer(spy).translate(lines: Self.lines(2), into: "zh-Hans")
    }
    #expect(spy.prompts.count == 2)
  }

  @Test func anAnswerWithoutJSONIsAskedForAgain() async throws {
    let replies = Replies(["Sorry, I cannot.", #"{"lines": ["一"]}"#])
    let spy = KeyPointWriterTests.Spy { _ in replies.next() }

    #expect(try await Self.writer(spy).translate(lines: Self.lines(1), into: "zh") == ["一"])
  }

  @Test func anOutlineHasChaptersInOrder() async throws {
    let spy = KeyPointWriterTests.Spy { _ in
      #"{"chapters": [{"start": 0, "title": "Why"}, {"start": 6, "title": "How"}]}"#
    }

    let outline = try await Self.writer(spy).outline(try Self.transcript(5), title: "Talk")

    #expect(outline.chapters.map(\.title) == ["Why", "How"])
    #expect(outline.chapters.map(\.start) == [.zero, .seconds(6)])
    #expect(spy.prompts.first?.contains("[2.0-4.0] Line 1.") == true)
    #expect(spy.prompts.first?.contains("\"Talk\"") == true)
    #expect(spy.prompts.first?.contains("keyPoints") == false)
  }

  @Test func missingIndexedLineOnlyPatchesTheMissingLine() async throws {
    let replies = Replies([
      #"{"items":[{"i":1,"t":"一"},{"i":3,"t":"三"}]}"#,
      #"{"lines":["二"]}"#,
    ])
    let spy = KeyPointWriterTests.Spy { _ in replies.next() }
    let lines = try await Self.writer(spy).translate(lines: Self.lines(3), into: "zh-Hans")
    #expect(lines == ["一", "二", "三"])
    #expect(spy.prompts.count == 2)
    #expect(spy.prompts[1].contains("Line 1."))
    #expect(!spy.prompts[1].contains("Line 0."))
  }

  @Test func chaptersOutOfOrderAreSortedAndDeduplicated() async throws {
    let replies = Replies([
      #"{"chapters": [{"start": 6, "title": "B"}, {"start": 0, "title": "A"}]}"#
    ])
    let spy = KeyPointWriterTests.Spy { _ in replies.next() }

    #expect(
      try await Self.writer(spy).outline(try Self.transcript(5), title: "T").chapters.map(\.title) == ["A", "B"])
    #expect(spy.prompts.count == 1)
  }

  @Test func anUnrepresentableChapterTimeIsAskedForAgain() async throws {
    let replies = Replies([
      #"{"chapters": [{"start": 1e40, "title": "Outside"}]}"#,
      #"{"chapters": [{"start": 0, "title": "First"}]}"#,
    ])
    let spy = KeyPointWriterTests.Spy { _ in replies.next() }
    let outline = try await Self.writer(spy).outline(try Self.transcript(3), title: "Talk")
    #expect(outline.chapters.map(\.title) == ["First"])
    #expect(spy.prompts.count == 2)
  }

  @Test func piecesOfAnOutlineAreJoinedWithoutRepeatingAChapter() async throws {
    let spy = KeyPointWriterTests.Spy { prompt in
      prompt.contains("part 1 of 2")
        ? #"{"chapters": [{"start": 0, "title": "A"}]}"#
        : #"{"chapters": [{"start": 400, "title": "A"}, {"start": 402, "title": "B"}]}"#
    }
    var writer = Self.writer(spy)
    writer.outlinePiece = 150
    let outline = try await writer.outline(try Self.transcript(250), title: "T")

    #expect(outline.chapters.map(\.title) == ["A", "B"])
  }
}
