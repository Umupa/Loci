import Foundation
import LociModel
import Testing

@testable import LociGlance

/// What each widget size shows of a panel.
struct PanelFaceTests {
  static func panel(_ rows: [PanelRow]) -> GlancePanel {
    Samples.glance([.panel(Samples.panel("desk", rows: rows))]).panels[0]
  }

  @Test func theRoundLockScreenWidgetRingsItemsAndGaugesACell() {
    #expect(PanelFace.circular(Self.panel([.items(Samples.items([true, false, false]))])) == .ring(done: 1, of: 3))
    #expect(
      PanelFace.circular(Self.panel([.sentence("s"), .cells([PanelCell(label: "PE", value: "38")])]))
        == .value("38", label: "PE"))
    #expect(PanelFace.circular(Self.panel([.sentence("s")])) == .initial("D"))
  }

  @Test func theSmallWidgetShowsItsStrongestThing() {
    #expect(
      PanelFace.small(Self.panel([.sentence("s"), .items(Samples.items([false, false, false, false]))]))
        == .items(section: "today", Array(Samples.items([false, false, false, false]).items.prefix(3))))
    #expect(
      PanelFace.small(Self.panel([.sentence("s"), .prominent(title: "T", subtitle: "u")]))
        == .prominent(title: "T", subtitle: "u"))
    #expect(PanelFace.small(Self.panel([.sentence("s")])) == .sentence("s"))
  }

  @Test func biggerWidgetsShowMoreLines() {
    let panel = Self.panel([.sentence("s"), .list((1...8).map { PanelListItem(title: "l\($0)") })])
    #expect(PanelFace.lines(panel, room: 3) == ["l1", "l2", "l3"])
    #expect(PanelFace.lines(panel, room: 7).count == 7)
  }

  @Test func theSentenceDropsItsBoldMarksForTheLockScreen() {
    #expect(PanelFace.sentence(Self.panel([.sentence("**Two** left")])) == "Two left")
  }

  @Test func aLineOfTextFallsBackFromTheSentenceToItemsAndThenLines() {
    #expect(PanelFace.summary(Self.panel([.sentence("**Two** left"), .items(Samples.items([true]))])) == "Two left")
    #expect(PanelFace.summary(Self.panel([.items(Samples.items([true, false]))])) == "1/2")
    #expect(
      PanelFace.summary(
        Self.panel([.list([PanelListItem(title: "a"), PanelListItem(title: "b"), PanelListItem(title: "c")])]))
        == "a · b")
  }
}
