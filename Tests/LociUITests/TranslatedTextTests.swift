import AppKit
import LociModel
import Testing

@testable import LociUI

/// An article set with its translation beside or in place of each passage (T-S3, T-S4).
@MainActor
struct TranslatedTextTests {
  static let markdown = """
    # The Tail at Scale

    Systems that respond **quickly** feel more fluid.

    ```
    let x = 1
    ```

    - Shared resources
    """

  static let translation = ShownTranslation(
    passages: [
      "# The Tail at Scale": "# 规模化下的长尾", "Systems that respond **quickly** feel more fluid.": "响应**快**的系统用起来更流畅。",
      "Shared resources": "共享资源",
    ], mode: .both)

  static func text(_ mode: SubtitleMode?) -> ReadingText {
    ReadingText(
      markdown: markdown,
      translation: mode.map { ShownTranslation(passages: translation.passages, mode: $0) })
  }

  @Test func theOriginalAloneReadsAsIfThereWereNoTranslation() {
    #expect(Self.text(.original).plain == Self.text(nil).plain)
  }

  @Test func sideBySideEachTranslationFollowsItsPassageAndCodeIsNotRepeated() {
    let plain = Self.text(.both).plain
    #expect(plain.contains("The Tail at Scale\n规模化下的长尾\n"))
    #expect(plain.contains("feel more fluid.\n响应快的系统用起来更流畅。\n"))
    #expect(plain.contains("共享资源"))
    #expect(plain.components(separatedBy: "let x = 1").count == 2)
  }

  @Test func aTitlesTranslationUnderItIsSetWellBelowTheTitleAndNoSmallerThanTheText() throws {
    let text = Self.text(.both)
    let plain = text.plain as NSString
    let title = try #require(Self.size(at: plain.range(of: "The Tail at Scale").location, in: text))
    let gloss = try #require(Self.size(at: plain.range(of: "规模化下的长尾").location, in: text))
    let bodyGloss = try #require(Self.size(at: plain.range(of: "响应快的系统").location, in: text))
    #expect(gloss <= title * 0.65)
    #expect(gloss >= bodyGloss)
  }

  static func size(at location: Int, in text: ReadingText) -> CGFloat? {
    (text.string.attribute(.font, at: location, effectiveRange: nil) as? NSFont)?.pointSize
  }

  @Test func theTranslationAloneHidesThePassagesItTranslates() {
    let plain = Self.text(.translation).plain
    #expect(!plain.contains("feel more fluid"))
    #expect(plain.contains("响应快的系统用起来更流畅。"))
    #expect(plain.contains("let x = 1"))
  }

  @Test func aQuoteFromTheOriginalIsFoundWhicheverWayTheArticleIsShown() throws {
    let quote = try #require(Self.text(nil).quote(Self.range(of: "respond quickly", in: Self.text(nil))))
    for mode in SubtitleMode.allCases {
      let text = Self.text(mode)
      let found = try #require(text.range(of: quote.quote))
      let shown = (text.plain as NSString).substring(with: found)
      #expect(shown == (mode == .translation ? "响应快的系统用起来更流畅。" : "respond quickly"))
    }
  }

  @Test func choosingWordsOfATranslationKeepsThoseWordsAndQuotesThePassageItTranslates() throws {
    for mode in [SubtitleMode.both, .translation] {
      let text = Self.text(mode)
      let passage = try #require(text.quote(Self.range(of: "流畅", in: text)))
      #expect(passage.excerpt == "流畅")
      let found = try #require(Self.text(nil).range(of: passage.quote))
      #expect(
        (Self.text(nil).plain as NSString).substring(with: found) == "Systems that respond quickly feel more fluid.")
    }
  }

  @Test func aHighlightMadeOnATranslationMarksOnlyTheChosenWords() throws {
    let text = Self.text(.both)
    let passage = try #require(text.quote(Self.range(of: "流畅", in: text)))
    let note = try Note(
      id: EntityID(), locator: .item(EntityID(), .quote(passage.quote)), excerpt: passage.excerpt,
      savedAt: Timestamp(millisecondsSince1970: 0))

    for order in SubtitleStyle.BilingualOrder.allCases {
      for mode in [SubtitleMode.both, .translation] {
        let shown = ReadingText(
          markdown: Self.markdown,
          translation: ShownTranslation(passages: Self.translation.passages, mode: mode, order: order))
        let range = try #require(PlacedNote.place([note], in: shown).first?.range)
        #expect((shown.plain as NSString).substring(with: range) == "流畅")
      }
    }
    let original = Self.text(.original)
    let range = try #require(PlacedNote.place([note], in: original).first?.range)
    #expect((original.plain as NSString).substring(with: range) == "Systems that respond quickly feel more fluid.")
  }

  @Test func wordsChosenAcrossATranslationAndItsOriginalQuoteTheOriginal() throws {
    let text = Self.text(.both)
    let start = Self.range(of: "fluid.", in: text).location
    let passage = try #require(
      text.quote(NSRange(location: start, length: Self.range(of: "响应", in: text).location + 2 - start)))
    #expect(passage.excerpt == "fluid.")
  }

  @Test func wordsAfterATranslationKeepTheirPlace() throws {
    let original = Self.text(nil)
    let quote = try #require(original.quote(Self.range(of: "Shared", in: original)))
    let text = Self.text(.both)
    let found = try #require(text.range(of: quote.quote))
    #expect((text.plain as NSString).substring(with: found) == "Shared")
  }

  @Test func withTheTranslationAboveEachPassageFollowsItsTranslation() {
    let text = ReadingText(
      markdown: Self.markdown,
      translation: ShownTranslation(passages: Self.translation.passages, mode: .both, order: .translationAbove))
    #expect(text.plain.contains("规模化下的长尾\nThe Tail at Scale\n"))
    #expect(text.plain.contains("响应快的系统用起来更流畅。\nSystems that respond quickly feel more fluid."))
  }

  @Test func withTheTranslationAboveAQuoteStillFindsTheOriginal() throws {
    let original = Self.text(nil)
    let text = ReadingText(
      markdown: Self.markdown,
      translation: ShownTranslation(passages: Self.translation.passages, mode: .both, order: .translationAbove))
    for words in ["respond quickly", "Shared"] {
      let quote = try #require(original.quote(Self.range(of: words, in: original)))
      let found = try #require(text.range(of: quote.quote))
      #expect((text.plain as NSString).substring(with: found) == words)
    }
    let passage = try #require(text.quote(Self.range(of: "流畅", in: text)))
    #expect(passage.excerpt == "流畅")
  }

  private static func range(of words: String, in text: ReadingText) -> NSRange {
    (text.plain as NSString).range(of: words)
  }
}
