import Testing

@testable import LociMobileUI

struct QuotedQuestionTests {
  @Test func aQuestionAboutALineIsSentWithTheLineQuotedAboveIt() {
    let question = QuotedQuestion(quote: "#2394 fix(vmm): 修复挂起", question: "是一回事吗？")
    #expect(question.message == "> #2394 fix(vmm): 修复挂起\n\n是一回事吗？")
    #expect(QuotedQuestion(message: question.message) == question)
  }

  @Test func aMessageThatDoesNotBeginWithAQuoteIsAPlainMessage() {
    #expect(QuotedQuestion(message: "是一回事吗？") == nil)
    #expect(QuotedQuestion(message: "> 只有引用") == nil)
  }
}
