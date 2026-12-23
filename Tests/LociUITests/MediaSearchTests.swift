import Foundation
import LociModel
import Testing

@testable import LociUI

/// Verifies transcript search matching, scrubber key-point hover lookup, and corner dock-avoidance geometry.
struct MediaSearchTests {
  @Test func transcriptSearchMatchesBothOriginalAndTranslatedLinesCaseInsensitively() throws {
    let segments = try [
      Transcript.Segment(start: .seconds(0), end: .seconds(5), text: "KV cache matters for long context."),
      Transcript.Segment(start: .seconds(5), end: .seconds(10), text: "Scheduler preemption happens next."),
      Transcript.Segment(start: .seconds(10), end: .seconds(15), text: "Another topic."),
    ]
    let transcript = try Transcript(language: "en", origin: .platform, segments: segments)
    let translation = try Translation(
      language: "zh-Hans", lines: ["长上下文离不开键值缓存。", "接下来讨论调度器抢占。", "另一个话题。"])
    let readable = ReadableTranscript(transcript: transcript, translations: [translation], language: "zh-Hans")

    #expect(TranscriptSearch.matches(in: readable, query: "kv CACHE") == [0])
    #expect(TranscriptSearch.matches(in: readable, query: "抢占") == [1])
    #expect(TranscriptSearch.matches(in: readable, query: "   ") == [])
  }

  @Test func timelineFindsTheKeyPointCoveringAHoveredTime() throws {
    let point = try KeyPoint(
      place: .time(try TimeSpan(start: .seconds(20), end: .seconds(40))),
      title: "Core insight", reason: "Explains the tradeoff.")
    let timeline = Timeline(length: .seconds(100), outline: nil, keyPoints: [point])

    #expect(timeline.keyPoint(at: .seconds(10)) == nil)
    #expect(timeline.keyPoint(at: .seconds(25)) == point)
    #expect(timeline.keyPoint(at: .seconds(50)) == nil)
  }

  @Test func bottomCornersReportBottomPlacementForTaskDockClearance() {
    #expect(Corner.bottomTrailing.isBottom)
    #expect(Corner.bottomLeading.isBottom)
    #expect(!Corner.topTrailing.isBottom)
    #expect(!Corner.topLeading.isBottom)
  }
}
