import Foundation
import Testing

@testable import LociMobileUI

struct MobileLayoutTests {
  @Test func aNarrowWindowUsesThePhoneLayout() {
    for width: CGFloat in [320, 402, 590, 683, 719] {
      let layout = MobileLayout(width: width)
      #expect(layout.kind == .phone)
      #expect(!layout.isSplit)
      #expect(layout.sidebar == width)
      #expect(layout.detail == width)
    }
  }

  @Test func aWideWindowSplitsTheLibraryBesideTheReadingPane() {
    for width: CGFloat in [720, 744, 834, 1032, 1180, 1366] {
      let layout = MobileLayout(width: width)
      #expect(layout.kind == .split)
      #expect(layout.isSplit)
      #expect((320...400).contains(layout.sidebar))
      #expect(layout.sidebar + layout.detail == width)
    }
  }
}
