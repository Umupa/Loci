import AppKit
import LociModel
import Testing

@testable import LociUI

/// A prompt set as a code block, read with its translation in a box of its own beside it (T-S6).
@MainActor
struct TranslatedBlockTests {
  static let prompt = "```\nYou are a patient tutor.\nAsk one question about {{topic}}.\n```"
  static let markdown = """
    Give the model a role.

    \(prompt)

    ```python
    client.create(model="m")
    ```
    """

  static func text(_ mode: SubtitleMode?, order: SubtitleStyle.BilingualOrder = .translationAbove) -> ReadingText {
    ReadingText(
      markdown: markdown,
      translation: mode.map {
        ShownTranslation(
          passages: [
            "Give the model a role.": "先给模型一个角色。",
            prompt: "```\n你是一位耐心的导师。\n就 {{topic}} 问一个问题。\n```",
          ], mode: $0, order: order)
      })
  }

  @Test func withTranslationOnTopTheTranslatedBoxComesFirstAndTheOriginalBoxRightUnderIt() {
    let plain = Self.text(.both).plain
    #expect(plain.contains("你是一位耐心的导师。\n就 {{topic}} 问一个问题。\nYou are a patient tutor.\nAsk one question"))
    #expect(plain.components(separatedBy: "client.create").count == 2)
  }

  @Test func withTheOriginalOnTopTheTranslatedBoxFollowsIt() {
    let plain = Self.text(.both, order: .originalAbove).plain
    #expect(plain.contains("Ask one question about {{topic}}.\n你是一位耐心的导师。"))
  }

  @Test func bothBoxesAreCodeBoxesAndEachCopiesItsOwnText() {
    let text = Self.text(.both)
    let plain = text.plain as NSString
    for words in ["你是一位耐心的导师", "You are a patient tutor"] {
      let decoration =
        text.string.attribute(
          BlockDecoration.key, at: plain.range(of: words).location, effectiveRange: nil) as? String
      #expect(decoration.flatMap(BlockDecoration.init(rawValue:)) != nil)
    }
    #expect(text.codeBlocks.map(\.code).contains("你是一位耐心的导师。\n就 {{topic}} 问一个问题。\n"))
    #expect(text.codeBlocks.count == 3)
  }

  @Test func theTranslationAloneShowsOnlyTheTranslatedBoxAndTheCode() {
    let plain = Self.text(.translation).plain
    #expect(!plain.contains("patient tutor"))
    #expect(plain.contains("你是一位耐心的导师。"))
    #expect(plain.contains("client.create"))
  }

  @Test func theOriginalAloneReadsAsIfThereWereNoTranslation() {
    #expect(Self.text(.original).plain == Self.text(nil).plain)
    #expect(Self.text(.both).original == Self.text(nil).plain)
  }

  @Test func aTranslationThatLostItsFencesStillShowsItsLines() {
    #expect(MarkdownRenderer.blockText("你好。\n- 第二行\n") == "你好。\n- 第二行")
    #expect(MarkdownRenderer.blockText("```\n你好。\n```") == "你好。\n")
  }
}
