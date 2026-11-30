import Foundation
import Testing

@testable import LociMobileUI

struct MobileLayoutTests {
  @Test func aNarrowWindowIsThePhone() {
    for width: CGFloat in [320, 402, 590, 683, 719] {
      #expect(MobileLayout(width: width).kind == .phone)
    }
  }

  @Test func aMiddleWindowPutsTheConversationBesideOneColumnOfPanels() {
    for width: CGFloat in [720, 744, 834, 1032, 1179] {
      let layout = MobileLayout(width: width)
      #expect(layout.kind == .beside)
      #expect(layout.columns == 1)
      #expect((380...480).contains(layout.panels))
      #expect(layout.panels + layout.talk == width)
    }
  }

  @Test func aWideWindowGivesThePanelsTwoColumns() {
    for width: CGFloat in [1180, 1194, 1366] {
      let layout = MobileLayout(width: width)
      #expect(layout.kind == .wide)
      #expect(layout.columns == 2)
      #expect((420...500).contains(layout.talk))
      #expect(layout.panels + layout.talk == width)
    }
  }

  @Test func onlyThePhoneTurnsThePageToTheConversation() {
    #expect(!MobileLayout(width: 402).showsTalk)
    #expect(MobileLayout(width: 834).showsTalk)
  }

  @Test func eachPanelGoesIntoTheShortestColumnInTheirOrder() {
    #expect(PanelColumns.assign([200, 100, 50, 300], columns: 2, gap: 0) == [0, 1, 1, 1])
    #expect(PanelColumns.assign([100, 100, 100], columns: 2, gap: 0) == [0, 1, 0])
    #expect(PanelColumns.assign([nil, 400, 80], columns: 2, gap: 0) == [0, 1, 0])
    #expect(PanelColumns.assign([100, 100], columns: 1) == [0, 0])
  }
}

struct SheetPlaceTests {
  @Test func inAWideWindowThePanelOpensAsASheetInTheMiddle() {
    #expect(SheetClip.centered(in: CGSize(width: 1366, height: 1024)) == CGRect(x: 243, y: 28, width: 880, height: 968))
    #expect(SheetClip.centered(in: CGSize(width: 834, height: 1210)) == CGRect(x: 40, y: 28, width: 754, height: 1154))
  }
}
