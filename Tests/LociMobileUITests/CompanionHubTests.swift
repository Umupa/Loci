import Foundation
import LociModel
import SwiftUI
import Testing

@testable import LociMobileUI

struct CompanionHubTests {
  @Test func followingTheSystemLeavesTheSchemeToIt() {
    #expect(PhoneAppearance.auto.scheme == nil)
    #expect(PhoneAppearance.light.scheme == .light)
    #expect(PhoneAppearance.dark.scheme == .dark)
  }

  @MainActor @Test func theHubOpensWithoutClosingTheReading() throws {
    let article = try Item(id: EntityID(), kind: .article, title: "a")
    let shell = MobileShell()
    shell.open(.read(article, at: nil))
    shell.openHub()
    #expect(shell.hubOpen)
    #expect(shell.reading == .read(article, at: nil))
  }

  /// The ring round the settings button is how far the episode has played, and empty until its length is known.
  @Test func theRingIsHowFarTheEpisodeHasPlayed() {
    #expect(ListenRing.progress(.seconds(30), of: .seconds(120)) == 0.25)
    #expect(ListenRing.progress(.seconds(200), of: .seconds(120)) == 1)
    #expect(ListenRing.progress(.seconds(30), of: nil) == 0)
  }
}
