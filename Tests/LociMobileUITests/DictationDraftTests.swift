import Testing

@testable import LociMobileUI

/// IP-S76: words heard go into the composer as they are said, after what was typed.
struct DictationDraftTests {
  @Test func wordsHeardFollowWhatWasAlreadyTyped() {
    var draft = DictationDraft(before: "帮我看看")

    draft.hear(settled: "这段代码", guess: "")

    #expect(draft.text == "帮我看看这段代码")
  }

  @Test func aGuessIsReplacedByTheNextOne() {
    var draft = DictationDraft(before: "")

    draft.hear(settled: "", guess: "今天天")
    draft.hear(settled: "今天天气", guess: "怎么")

    #expect(draft.text == "今天天气怎么")
  }

  @Test func stoppingKeepsTheSettledWordsAndDropsTheGuess() {
    var draft = DictationDraft(before: "")

    draft.hear(settled: "今天天气", guess: "怎")

    #expect(draft.kept == "今天天气")
  }

  @Test func englishAfterEnglishIsSpaced() {
    var draft = DictationDraft(before: "Hello")

    draft.hear(settled: "world", guess: "")

    #expect(draft.text == "Hello world")
  }
}
