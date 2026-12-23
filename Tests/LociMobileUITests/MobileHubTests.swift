import Foundation
import LociModel
import SwiftUI
import Testing

@testable import LociMobileUI

struct MobileHubTests {
  @Test func followingTheSystemLeavesTheSchemeToIt() {
    #expect(PhoneAppearance.auto.scheme == nil)
    #expect(PhoneAppearance.light.scheme == .light)
    #expect(PhoneAppearance.dark.scheme == .dark)
  }

  @MainActor @Test func theHubOpensWithoutClosingTheReading() throws {
    let article = try Item(id: EntityID(), kind: .article, title: "a")
    let shell = MobileShell()
    shell.open(.read(article, at: nil))
    shell.openHub()
    #expect(shell.hubOpen)
    #expect(shell.reading == .read(article, at: nil))
  }

  /// The ring round the settings button is how far the episode has played, and empty until its length is known.
  @Test func theRingIsHowFarTheEpisodeHasPlayed() {
    #expect(ListenRing.progress(.seconds(30), of: .seconds(120)) == 0.25)
    #expect(ListenRing.progress(.seconds(200), of: .seconds(120)) == 1)
    #expect(ListenRing.progress(.seconds(30), of: nil) == 0)
  }

  @Test func drawerTracksCurrentChapterSentenceAndFittingTranslation() throws {
    let chapters = [
      try Outline.Chapter(start: .seconds(0), title: "Intro"),
      try Outline.Chapter(start: .seconds(60), title: "Deep Dive"),
      try Outline.Chapter(start: .seconds(180), title: "Outro"),
    ]
    #expect(ListenMediaFollow.chapterIndex(in: chapters, at: .seconds(0)) == 0)
    #expect(ListenMediaFollow.chapterIndex(in: chapters, at: .seconds(59)) == 0)
    #expect(ListenMediaFollow.chapterIndex(in: chapters, at: .seconds(60)) == 1)
    #expect(ListenMediaFollow.chapterIndex(in: chapters, at: .seconds(240)) == 2)

    let segments = [
      try Transcript.Segment(start: .seconds(5), end: .seconds(12), text: "Hello"),
      try Transcript.Segment(start: .seconds(15), end: .seconds(25), text: "World"),
    ]
    #expect(ListenMediaFollow.segmentIndex(in: segments, at: .seconds(2)) == nil)
    #expect(ListenMediaFollow.segmentIndex(in: segments, at: .seconds(5)) == 0)
    #expect(ListenMediaFollow.segmentIndex(in: segments, at: .seconds(14)) == 0)
    #expect(ListenMediaFollow.segmentIndex(in: segments, at: .seconds(16)) == 1)

    let transcript = try Transcript(language: "en", origin: .platform, segments: segments)
    let wrongCount = try LociModel.Translation(language: "zh-Hans", lines: ["你好"])
    let fitting = try LociModel.Translation(language: "zh-Hans", lines: ["你好", "世界"])
    let page = MediaPage(
      transcript: transcript, translations: [wrongCount, fitting], outline: try Outline(chapters: chapters),
      hasCover: false, downloaded: false)
    #expect(ListenMediaFollow.translation(for: page) == fitting)
  }
}
