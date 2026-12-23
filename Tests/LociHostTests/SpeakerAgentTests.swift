import LociModel
import Synchronization
import Testing

@testable import LociHost

struct SpeakerAgentTests {
  @Test func speakerNamesUseOneCallWithTheEpisodeDescriptionAndOpening() async throws {
    let prompts = Mutex<[String]>([])
    let writing = TranscriptWriting(parallelism: 1, author: "model") { prompt in
      prompts.withLock { $0.append(prompt) }
      return #"{"names": {"1": " Maya Chen ", "2": "", "9": "Unknown ID"}}"#
    }
    let transcript = try Transcript(
      language: "en", origin: .platform,
      segments: [
        try .init(start: .zero, end: .seconds(2), text: "I'm Maya.", speaker: 1),
        try .init(start: .seconds(2), end: .seconds(4), text: "Welcome.", speaker: 2),
        try .init(start: .seconds(150), end: .seconds(152), text: "Hi, I'm Alex joining late.", speaker: 3),
      ])

    let names = try await writing.nameSpeakers(
      in: transcript, description: "A show with Maya Chen and Alex Rivera.", title: "Episode 42 with Alex")

    #expect(names == [1: "Maya Chen"])
    let sent = prompts.withLock { $0 }
    #expect(sent.count == 1)
    #expect(sent.first?.contains("A show with Maya Chen and Alex Rivera.") == true)
    #expect(sent.first?.contains("Episode 42 with Alex") == true)
    #expect(sent.first?.contains("I'm Maya.") == true)
    #expect(sent.first?.contains("Hi, I'm Alex joining late.") == true)
  }

  @Test func aGuestEnteringAfterTwoMinutesCanBeNamed() async throws {
    let writing = TranscriptWriting(parallelism: 1, author: "model") { _ in
      #"{"names": {"1": "Maya Chen", "3": "Alex Rivera"}}"#
    }
    let transcript = try Transcript(
      language: "en", origin: .platform,
      segments: [
        try .init(start: .zero, end: .seconds(2), text: "Welcome to the show.", speaker: 1),
        try .init(start: .seconds(200), end: .seconds(205), text: "Thanks Maya, I'm Alex Rivera.", speaker: 3),
      ])

    let names = try await writing.nameSpeakers(in: transcript, description: "Guest: Alex Rivera", title: "Interview")
    #expect(names == [1: "Maya Chen", 3: "Alex Rivera"])
  }

  @Test func anUnusableSpeakerAnswerDoesNotSpendAnotherCall() async throws {
    let prompts = Mutex<[String]>([])
    let writing = TranscriptWriting(parallelism: 1, author: "model") { prompt in
      prompts.withLock { $0.append(prompt) }
      return "There isn't enough evidence."
    }
    let transcript = try Transcript(
      language: nil, origin: .platform,
      segments: [try .init(start: .zero, end: .seconds(2), text: "Welcome.", speaker: 1)])

    let names = try await writing.nameSpeakers(in: transcript, description: nil)

    #expect(names.isEmpty)
    #expect(prompts.withLock { $0.count } == 1)
  }
}
