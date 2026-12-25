import LociModel
import Testing

@testable import LociHost

/// What a model is asked when an article's prose block is among the passages (T-S6).
struct TranslationPromptTests {
  static let prompt = TranslationPrompt(
    kind: .article, language: "zh-Hans", instructions: TranslationSettings.defaultArticlePrompt)
  static let block = "```\nYou are a tutor.\n- Ask about {{topic}} inside <notes>.\n```"

  @Test func aBatchWithAProseBlockAsksToKeepItsFencesLinesAndPlaceholders() {
    let request = Self.prompt.request(for: ["A paragraph.", Self.block])
    #expect(request.contains("fence"))
    #expect(request.contains("line break"))
    #expect(request.contains("{{"))
    #expect(request.contains(#"You are a tutor.\n- Ask about {{topic}} inside <notes>."#))
  }

  @Test func aBatchWithoutOneIsAskedAsBefore() {
    let request = Self.prompt.request(for: ["A paragraph."])
    #expect(!request.contains("fence"))
  }
}
