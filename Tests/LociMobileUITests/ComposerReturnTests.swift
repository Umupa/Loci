import Testing

@testable import LociMobileUI

struct ComposerReturnTests {
  @Test func oneLineBreakTypedAnywhereIsTheReturnKey() {
    #expect(ComposerReturn(from: "今天先做哪件？", to: "今天先做哪件？\n") != nil)
    #expect(ComposerReturn(from: "先做\n再做", to: "先做\n\n再做") != nil)
  }

  @Test func pastedLinesAndOtherEditsAreNot() {
    #expect(ComposerReturn(from: "先做", to: "先做\n再做") == nil)
    #expect(ComposerReturn(from: "先做", to: "先做吧") == nil)
    #expect(ComposerReturn(from: "先做\n", to: "先做") == nil)
    #expect(ComposerReturn(from: "先做", to: "先\n") == nil)
  }
}
