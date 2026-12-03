import Foundation
import LociModel
import Testing

struct PanelOrderTests {
  static func slot(_ name: String) -> PanelSlot {
    .panel(Panel(name: name, title: name, follow: name, body: .rows([])))
  }

  static func names(_ slots: [PanelSlot]) -> [PanelPlace] { slots.map(\.place) }

  @Test func theKeptOrderPutsThePanelsInIt() {
    let slots = ["a", "b", "c"].map(Self.slot)

    let arranged = PanelOrder.arranged(slots, by: [.panel("c"), .panel("a"), .panel("b")])

    #expect(Self.names(arranged) == [.panel("c"), .panel("a"), .panel("b")])
  }

  @Test func aPanelTheOrderDoesNotKnowStaysWhereTheMacPutIt() {
    let slots = [PanelSlot.reading([])] + ["a", "new", "b"].map(Self.slot)

    let arranged = PanelOrder.arranged(slots, by: [.panel("b"), .panel("a")])

    #expect(Self.names(arranged) == [.reading, .panel("b"), .panel("new"), .panel("a")])
  }

  @Test func aPanelTheMacNoLongerHasIsLeftOut() {
    let arranged = PanelOrder.arranged(["a", "b"].map(Self.slot), by: [.panel("gone"), .panel("b"), .panel("a")])

    #expect(Self.names(arranged) == [.panel("b"), .panel("a")])
  }

  @Test func noKeptOrderIsTheMacsOrder() {
    let slots = ["a", "b"].map(Self.slot)

    #expect(PanelOrder.arranged(slots, by: []) == slots)
  }

  @Test func aMovedPanelGoesInFrontOfTheOneItWasDroppedOn() {
    let places: [PanelPlace] = [.reading, .panel("a"), .panel("b"), .panel("c")]

    #expect(
      PanelOrder.moving(.panel("c"), before: .panel("a"), in: places) == [
        .reading, .panel("c"), .panel("a"), .panel("b"),
      ])
    #expect(
      PanelOrder.moving(.reading, before: nil, in: places) == [.panel("a"), .panel("b"), .panel("c"), .reading])
    #expect(PanelOrder.moving(.panel("a"), before: .panel("a"), in: places) == places)
  }
}
