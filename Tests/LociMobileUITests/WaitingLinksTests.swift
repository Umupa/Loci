import Foundation
import LociModel
import Testing

@testable import LociMobileUI

/// IP-S34: the line that says shared links are waiting.
struct WaitingLinksTests {
  static func entry(failure: HostError? = nil) -> WaitingLinks.Entry {
    WaitingLinks.Entry(id: EntityID(), url: URL(string: "https://example.com/a")!, why: nil, failure: failure)
  }

  @Test func nothingWaitingShowsNothing() {
    #expect(WaitingLinks.none.summary == nil)
  }

  @Test func waitingLinksAreCountedForTheMac() {
    let waiting = WaitingLinks(mac: "MacBook Pro", entries: [Self.entry(), Self.entry()])
    #expect(waiting.summary == .waiting(2, mac: "MacBook Pro"))
  }

  @Test func aRefusedLinkIsWhatTheLineSays() {
    let waiting = WaitingLinks(mac: "MacBook Pro", entries: [Self.entry(), Self.entry(failure: .olderMac)])
    #expect(waiting.summary == .refused(1))
  }

  @Test func eachRefusalHasOneLine() {
    let refusals: [HostError] = [.olderMac, .invalidRequest("x"), .notFound("y")]
    #expect(Set(refusals.map { String(localized: WaitingLinks.Entry.reason(for: $0)) }).count == 2)
  }
}
