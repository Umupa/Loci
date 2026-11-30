import Foundation
import LociModel
import Testing

@testable import LociUI

struct AskedMessageTests {
  @Test func aQuestionAboutAPanelLineShowsTheLineAboveTheQuestion() {
    let words = QuotedQuestion(quote: "红利低波 1.284 +1.12%", question: "为什么跑赢？").message
    let prompt = Prompt(text: words, purpose: .chat)

    #expect(prompt.lineQuestion(words) == QuotedQuestion(quote: "红利低波 1.284 +1.12%", question: "为什么跑赢？"))
  }

  @Test func aPlainQuestionOrOneAboutAPassageHasNoQuotedLine() throws {
    let plain = Prompt(text: "为什么跑赢？", purpose: .chat)
    #expect(plain.lineQuestion(plain.text) == nil)

    let words = "> 引用\n\n问"
    let locator = try #require(Locator("loci://library/\(EntityID())#quote=引用"))
    let passage = Prompt(
      text: words, purpose: .chat, passage: QuotedPassage(locator: locator, excerpt: "引用", note: EntityID()))
    #expect(passage.lineQuestion(words) == nil)
  }
}
