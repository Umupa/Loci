import Foundation
import LociModel
import Testing

@testable import LociMobileUI

/// IP-S31, IP-S32: what is taken from a share.
struct SharedInputTests {
  static let page = URL(string: "https://example.com/talk")!

  @Test func aSharedLinkComesBeforeTheText() {
    let input = SharedInput.link(urls: [Self.page], texts: ["see https://other.com/x"], title: "The talk")
    #expect(input == SharedInput(url: Self.page, title: "The talk"))
  }

  @Test func aLinkIsFoundInTextWithWordsAroundIt() {
    let input = SharedInput.link(urls: [], texts: ["Firecracker 快照复盘 https://example.com/talk 来自微信"], title: nil)
    #expect(input == SharedInput(url: Self.page, title: "Firecracker 快照复盘"))
  }

  @Test func textWithoutALinkGivesNothing() {
    #expect(SharedInput.link(urls: [], texts: ["just words"], title: "x") == nil)
  }

  @Test func onlyWebLinksAreTaken() {
    let mail = URL(string: "mailto:someone@example.com")!
    #expect(SharedInput.link(urls: [mail], texts: [], title: nil) == nil)
    #expect(
      SharedInput.link(urls: [mail, Self.page], texts: [], title: nil) == SharedInput(url: Self.page, title: nil))
  }

  @Test func aBlankTitleIsNone() {
    #expect(SharedInput.link(urls: [Self.page], texts: [], title: "  ")?.title == nil)
  }
}
