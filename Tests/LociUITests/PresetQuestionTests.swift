import Foundation
import LociModel
import Testing

@testable import LociUI

struct PresetQuestionTests {
  private static func offered(_ scene: ReadingScene?, passage: Bool = false, typed: String = "", busy: Bool = false)
    -> [PresetQuestion]
  {
    PresetQuestion.offered(in: scene, passage: passage, typed: typed, busy: busy)
  }

  @Test func articlesPapersVideosPodcastsAndLessonsEachOfferTheirOwnQuestions() {
    let sets = ReadingScene.allCases.map { Self.offered($0) }

    #expect(sets.allSatisfy { !$0.isEmpty })
    #expect(Set(sets).count == ReadingScene.allCases.count)
  }

  @Test func aLessonOffersToSumUpItsPoints() {
    #expect(Self.offered(.lesson).contains(.sumUp))
  }

  @Test func eachKindOfItemReadBesideTheConversationHasAScene() {
    #expect(ReadingScene(.article) == .article)
    #expect(ReadingScene(.paper) == .paper)
    #expect(ReadingScene(.video(duration: nil)) == .video)
    #expect(ReadingScene(.audio(duration: nil)) == .podcast)
    #expect(ReadingScene(.book) == nil)
  }

  @Test func aPickedPassageIsOfferedQuestionsAboutThePassageWhateverIsOpen() {
    let aboutPassage = Self.offered(.article, passage: true)

    #expect(aboutPassage.contains(.explain))
    #expect(Self.offered(.video, passage: true) == aboutPassage)
    #expect(aboutPassage != Self.offered(.article))
  }

  @Test func noQuestionsAreOfferedWhileTypingWhileLociAnswersOrInTheMainConversation() {
    #expect(Self.offered(.article, typed: "我想问").isEmpty)
    #expect(Self.offered(.article, busy: true).isEmpty)
    #expect(Self.offered(nil).isEmpty)
    #expect(!Self.offered(.article, typed: "  \n").isEmpty)
  }

  @Test func aPresetQuestionIsSentInTheLanguageTheWindowIsShownIn() {
    let chinese = PresetQuestion.sumUp.text(in: Locale(identifier: "zh-Hans"))
    let english = PresetQuestion.sumUp.text(in: Locale(identifier: "en"))

    #expect(chinese != english)
    #expect(!chinese.hasPrefix("preset."))
    #expect(!english.hasPrefix("preset."))
  }
}
