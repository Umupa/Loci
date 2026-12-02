import Foundation
import SwiftUI
import Testing

@testable import LociMobileUI

struct PhoneSettingsTests {
  @Test func followingTheSystemLeavesTheSchemeToIt() {
    #expect(PhoneAppearance.auto.scheme == nil)
    #expect(PhoneAppearance.light.scheme == .light)
    #expect(PhoneAppearance.dark.scheme == .dark)
  }

  @MainActor @Test func theFaceAtTheTopRightOpensTheSettings() {
    let shell = MobileShell(tab: .chat)
    shell.openSettings()
    #expect(shell.settingsOpen)
    #expect(shell.tab == .chat)
  }
}
