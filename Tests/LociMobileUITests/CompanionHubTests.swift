import Foundation
import SwiftUI
import Testing

@testable import LociMobileUI

struct CompanionHubTests {
  @Test func followingTheSystemLeavesTheSchemeToIt() {
    #expect(PhoneAppearance.auto.scheme == nil)
    #expect(PhoneAppearance.light.scheme == .light)
    #expect(PhoneAppearance.dark.scheme == .dark)
  }

  @MainActor @Test func theHubOpensOverThePageItWasOn() {
    let shell = MobileShell(tab: .chat)
    shell.openHub()
    #expect(shell.hubOpen)
    #expect(shell.tab == .chat)
  }

  /// IP-S90: the ring round the face is how far the episode has played, and empty until its length is known.
  @Test func theRingIsHowFarTheEpisodeHasPlayed() {
    #expect(ListenRing.progress(.seconds(30), of: .seconds(120)) == 0.25)
    #expect(ListenRing.progress(.seconds(200), of: .seconds(120)) == 1)
    #expect(ListenRing.progress(.seconds(30), of: nil) == 0)
  }
}
