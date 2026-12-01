import Testing

@testable import LociMobileUI

struct ComposerKeyTests {
  @Test func returnSendsWhatIsWritten() {
    #expect(ComposerKey(inserting: "\n", composing: false) == .send)
  }

  @Test func returnWhileAWordIsBeingComposedPutsTheWordInInstead() {
    #expect(ComposerKey(inserting: "\n", composing: true) == .type)
  }

  @Test func shiftReturnsLineBreakIsTyped() {
    #expect(ComposerKey(inserting: "\n", composing: false, breakingLine: true) == .type)
  }

  @Test func pastedLinesAndOtherWordsAreTyped() {
    #expect(ComposerKey(inserting: "先做\n再做", composing: false) == .type)
    #expect(ComposerKey(inserting: "好", composing: false) == .type)
  }
}
