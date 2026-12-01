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

  @Test func theWidgetsListItemsAsTheAppDoesPinnedFirstAndDoneLast() {
    var items = Samples.items([true, false, false, false])
    items.items[3].pinned = true
    let panel = Self.panel([.items(items)])

    #expect(PanelFace.small(panel) == .items(section: "today", [items.items[3], items.items[1], items.items[2]]))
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

  @Test func theLargeWidgetShowsEverythingThePanelHasInItsOrder() {
    let items = PanelItems(
      id: "today", checks: true,
      items: [
        PanelItem(id: "a", text: "a", by: .you, done: true), PanelItem(id: "b", text: "b", by: .loci, why: "why"),
      ])
    let panel = Self.panel([.sentence("**s**"), .cells([PanelCell(label: "PE", value: "38")]), .items(items)])
    #expect(
      PanelFace.large(panel, then: [])
        == [
          .sentence("**s**"), .cells([PanelCell(label: "PE", value: "38")]),
          .item(section: "today", items.items[1], detail: "why"), .item(section: "today", items.items[0], detail: nil),
        ])
  }

  @Test func aShortPanelLeavesTheLargeWidgetsRoomToTheHomePanelsAfterIt() {
    let short = Self.panel([.items(Samples.items([false, false]))])
    let next = Self.panel([.sentence("**Two** left")])
    let blocks = PanelFace.large(short, then: [next, next], room: 6)
    #expect(blocks.count == 4)
    #expect(blocks[2] == .next(next, summary: "Two left"))
  }

  @Test func theLargeWidgetStopsWhereItsRoomEnds() {
    let panel = Self.panel([.list((1...8).map { PanelListItem(title: "l\($0)") })])
    let blocks = PanelFace.large(panel, then: [Self.panel([.sentence("s")])], room: 5)
    #expect(blocks == (1...5).map { .line("l\($0)") })
  }
}
