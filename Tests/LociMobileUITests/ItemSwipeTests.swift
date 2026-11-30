import Foundation
import LociModel
import Testing

@testable import LociMobileUI

struct ItemSwipeTests {
  static let todo = PanelItem(id: "a", text: "回 E2B", by: .you)
  static let suggested = PanelItem(id: "b", text: "读 jailer", by: .loci, proposed: true, why: "昨天提过")
  static let section = PanelItems(id: "today", adds: true, checks: true, items: [todo, suggested])

  @Test func slidingFarEnoughRightTicksAndLeftPins() {
    #expect(ItemSwipe(offset: 80) == .tick)
    #expect(ItemSwipe(offset: -80) == .pin)
  }

  @Test func lettingGoShortOfTheReachDoesNothing() {
    #expect(ItemSwipe(offset: 40) == nil)
    #expect(ItemSwipe(offset: -71) == nil)
  }

  @Test func tickingTogglesDoneAndTakesASuggestion() {
    var done = Self.todo
    done.done = true
    #expect(ItemSwipe.tick.edit(on: Self.todo, in: Self.section) == .put(done, section: "today", at: 0))
    #expect(
      ItemSwipe.tick.edit(on: Self.suggested, in: Self.section) == .put(Self.suggested.taken, section: "today", at: 1))
  }

  @Test func pinningTogglesPinnedInPlace() {
    var pinned = Self.suggested
    pinned.pinned = true
    #expect(ItemSwipe.pin.edit(on: Self.suggested, in: Self.section) == .put(pinned, section: "today", at: 1))
  }

  @Test func aSectionWithoutCirclesOnlyPins() {
    let plain = PanelItems(id: "notes", items: [Self.todo])
    #expect(!ItemSwipe.allowed(.tick, in: plain))
    #expect(ItemSwipe.allowed(.pin, in: plain))
  }

  @Test func pinnedItemsShowFirstAndDoneOnesLast() {
    let items = [
      PanelItem(id: "1", text: "一", by: .you, done: true), PanelItem(id: "2", text: "二", by: .you),
      PanelItem(id: "3", text: "三", by: .you, pinned: true),
    ]
    #expect(ItemOrder.shown(items).map(\.id) == ["3", "2", "1"])
  }

  @Test func aNewItemGoesAtTheEndAsThePersonsOwn() {
    let new = NewItem(section: Self.section, id: "n1")
    #expect(new.edit("  订周四的会议室 ") == .put(.yours(id: "n1", text: "订周四的会议室"), section: "today", at: nil))
    #expect(new.edit("   ") == nil)
  }
}

struct PanelDragTests {
  @Test func aCarriedPanelIsKnownAgainWhereItIsDropped() {
    for place in [PanelPlace.reading, .panel("hold"), .pinned(EntityID(), "radar")] {
      #expect(PanelDrag(text: PanelDrag(place).text) == PanelDrag(place))
    }
    #expect(PanelDrag(text: "hold") == nil)
  }
}

struct SheetFillTests {
  static let chart = PanelRow.heat([])

  @Test func chartsShareTheRoomTheRowsLeave() {
    #expect(SheetFill.chartHeight(now: 240, measured: 400, room: 700, charts: 2) == 390)
    #expect(SheetFill.chartHeight(now: 390, measured: 700, room: 700, charts: 2) == 390)
  }

  @Test func chartsNeverGetShorterThanTheLeastAndAPanelWithoutChartsKeepsIt() {
    #expect(SheetFill.chartHeight(now: 300, measured: 1200, room: 700, charts: 1) == SheetFill.least)
    #expect(SheetFill.chartHeight(now: 240, measured: 300, room: 700, charts: 0) == SheetFill.least)
  }

  @Test func onlyChartRowsGrowAndPagesCountTheirBusiestPage() {
    #expect(SheetFill.charts(in: .rows([.sentence("一句"), Self.chart, .label("小标题"), Self.chart])) == 2)
    #expect(
      SheetFill.charts(
        in: .pages([PanelPage(name: "一", rows: [Self.chart]), PanelPage(name: "二", rows: [Self.chart, Self.chart])]))
        == 2)
  }
}
