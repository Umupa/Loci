import Foundation
import LociModel
import Synchronization
import Testing

@testable import LociHost

/// K-S3, K-S4: picks as many key points as asked, in the reader's language.
struct KeyPointWriterTests {
  typealias Replies = TranscriptAgentTests.Replies

  static let reader = KeyPointReader(language: "zh-Hans", why: "For the interview next week")

  final class Spy: Sendable {
    private let sent = Mutex<[String]>([])
    private let respond: @Sendable (String) -> String

    init(_ respond: @escaping @Sendable (String) -> String) {
      self.respond = respond
    }

    var prompts: [String] { sent.withLock { $0 } }

    func ask(_ prompt: String) -> String {
      sent.withLock { $0.append(prompt) }
      return respond(prompt)
    }
  }

  static func writer(_ spy: Spy, outlinePiece: Int = 200, passagePiece: Int = 150) -> TranscriptWriting {
    TranscriptWriting(outlinePiece: outlinePiece, passagePiece: passagePiece, parallelism: 1, author: "agent") {
      prompt in
      spy.ask(prompt)
    }
  }

  static func stretches(_ starts: [Int], length: Int = 4) -> String {
    let points = starts.map { #"{"start": \#($0), "end": \#($0 + length), "title": "T\#($0)", "reason": "R"}"# }
    return #"{"keyPoints": [\#(points.joined(separator: ", "))]}"#
  }

  static func transcript(_ count: Int) throws -> KeyPointSource {
    .transcript(try TranscriptAgentTests.transcript(count), title: "Talk")
  }

  @Test func aShortTranscriptIsPickedInOneTurnToTheChosenCount() async throws {
    let spy = Spy { _ in Self.stretches([0, 10, 20, 30]) }

    let points = try await Self.writer(spy).keyPoints(of: try Self.transcript(30), count: .some, for: Self.reader)

    #expect(points.count == 4)
    #expect(points.first?.span == (try TimeSpan(start: .zero, end: .seconds(4))))
    #expect(spy.prompts.count == 1)
    #expect(spy.prompts.first?.contains("Pick 4 to 6") == true)
  }

  @Test func aLongTranscriptIsPickedFromCandidatesToTheChosenCount() async throws {
    let spy = Spy { prompt in
      if prompt.contains("part 1 of 3") { return Self.stretches([0, 10, 20]) }
      if prompt.contains("part 2 of 3") { return Self.stretches([40, 50]) }
      if prompt.contains("part 3 of 3") { return Self.stretches([80, 90, 100, 110]) }
      return Self.stretches([10, 50, 90])
    }

    let points = try await Self.writer(spy, outlinePiece: 20).keyPoints(
      of: try Self.transcript(60), count: .few, for: Self.reader)

    #expect(points.compactMap(\.span?.start) == [.seconds(10), .seconds(50), .seconds(90)])
    #expect(spy.prompts.count == 4)
    #expect(spy.prompts.last?.contains("[40.0-44.0] T40: R") == true)
    #expect(spy.prompts.last?.contains("Pick 3 to 4") == true)
  }

  @Test func aFinalPickThatIsNotACandidateIsAskedAgain() async throws {
    let replies = Replies([Self.stretches([10, 50, 70]), Self.stretches([10, 50, 90])])
    let spy = Spy { prompt in
      if prompt.contains("part 1 of 2") { return Self.stretches([0, 10, 20]) }
      if prompt.contains("part 2 of 2") { return Self.stretches([50, 90]) }
      return replies.next()
    }

    let points = try await Self.writer(spy, outlinePiece: 25).keyPoints(
      of: try Self.transcript(50), count: .few, for: Self.reader)

    #expect(points.count == 3)
    #expect(spy.prompts.count == 4)
  }

  @Test func excessKeyPointsAreTruncatedInsteadOfDiscarded() async throws {
    let spy = Spy { _ in Self.stretches([0, 10, 20, 30, 40]) }

    let points = try await Self.writer(spy).keyPoints(of: try Self.transcript(30), count: .few, for: Self.reader)
    #expect(points.count == 4)
    #expect(spy.prompts.count == 1)
  }

  @Test func overlappingKeyPointsAreClampedCleanly() async throws {
    let spy = Spy { _ in Self.stretches([0, 5, 20], length: 6) }

    let points = try await Self.writer(spy).keyPoints(of: try Self.transcript(30), count: .few, for: Self.reader)

    #expect(points.count == 3)
    #expect(points[0].span?.end == .seconds(5))
    #expect(points[1].span?.start == .seconds(5))
    #expect(spy.prompts.count == 1)
  }

  @Test func reduceMatchesCandidatesByShortIntegerID() async throws {
    let spy = Spy { prompt in
      if prompt.contains("part 1 of 2") { return Self.stretches([0, 10]) }
      if prompt.contains("part 2 of 2") { return Self.stretches([50, 90]) }
      return
        #"{"keyPoints":[{"id":2,"title":"Pick A","reason":"R1"},{"id":3,"title":"Pick B","reason":"R2"},{"id":4,"title":"Pick C","reason":"R3"}]}"#
    }

    let points = try await Self.writer(spy, outlinePiece: 25).keyPoints(
      of: try Self.transcript(50), count: .few, for: Self.reader)

    #expect(points.compactMap(\.span?.start) == [.seconds(10), .seconds(50), .seconds(90)])
    #expect(spy.prompts.last?.contains("id=2 [10.0-14.0]") == true)
  }

  @Test func aShortSourceAsksForNoMoreThanItHas() async throws {
    let spy = Spy { _ in Self.stretches([0, 2], length: 2) }

    let points = try await Self.writer(spy).keyPoints(of: try Self.transcript(2), count: .some, for: Self.reader)

    #expect(points.count == 2)
    #expect(spy.prompts.first?.contains("Pick exactly 2") == true)
  }

  @Test func thePromptCarriesTheReadersLanguageAndWhyTheyKeptIt() async throws {
    let spy = Spy { _ in Self.stretches([0, 10, 20]) }

    _ = try await Self.writer(spy).keyPoints(of: try Self.transcript(30), count: .few, for: Self.reader)

    let prompt = try #require(spy.prompts.first)
    #expect(prompt.contains("`zh-Hans`"))
    #expect(prompt.contains("For the interview next week"))
    #expect(!prompt.contains("companion"))
    #expect(!prompt.contains("USER.md"))
  }

  @Test func withoutAReasonThePromptLeavesItOut() async throws {
    let spy = Spy { _ in Self.stretches([0, 10, 20]) }
    let reader = KeyPointReader(language: "en", why: nil)

    _ = try await Self.writer(spy).keyPoints(of: try Self.transcript(30), count: .few, for: reader)

    #expect(spy.prompts.first?.contains("The reader saved this") == false)
  }

  @Test func anArticlesKeyPointsAreItsParagraphs() async throws {
    let passages = ["# Tail at scale"] + (1...9).map { "Paragraph \($0)." }
    let spy = Spy { _ in
      #"{"keyPoints": [{"passage": 7, "title": "B", "reason": "R"}, {"passage": 2, "title": "A", "reason": "R"}, {"passage": 9, "title": "C", "reason": "R"}]}"#
    }

    let points = try await Self.writer(spy).keyPoints(
      of: .article(passages: passages, title: "Tail"), count: .few, for: Self.reader)

    #expect(points.compactMap(\.passage?.number) == [2, 7, 9])
    #expect(points.first?.passage?.text == "Paragraph 1.")
    #expect(spy.prompts.first?.contains("[7] Paragraph 6.") == true)
    #expect(spy.prompts.first?.contains("Heading: # Tail at scale") == true)
  }

  @Test func aPassageThatIsNotThereIsRefused() async throws {
    let spy = Spy { _ in
      #"{"keyPoints": [{"passage": 1, "title": "A", "reason": "R"}, {"passage": 2, "title": "B", "reason": "R"}, {"passage": 40, "title": "C", "reason": "R"}]}"#
    }

    await #expect(
      throws: HostError.invalidRequest(
        "The agent's answer could not be used: a key point names a passage that is not there")
    ) {
      try await Self.writer(spy).keyPoints(
        of: .article(passages: ["One.", "Two.", "Three."], title: "T"), count: .few, for: Self.reader)
    }
  }
}
