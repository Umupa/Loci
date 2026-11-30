import Foundation
import LociModel
import Testing

@testable import LociGlance

/// What the app keeps for the widgets and the live activities.
struct GlanceTests {
  @Test func atMostSixPanelsInThePhonesOwnOrder() {
    let slots = (1...8).map { PanelSlot.panel(Samples.panel("p\($0)", rows: [.sentence("s\($0)")])) }
    let glance = Samples.glance(slots, order: [.panel("p3"), .panel("p1")])

    #expect(glance.panels.map(\.ref.name) == ["p3", "p2", "p1", "p4", "p5", "p6"])
  }

  @Test func readingIsLeftOutAndPinnedPanelsKeepTheirProject() {
    let project = Project.ID()
    let glance = Samples.glance([
      .reading([]), .pinned(project, Samples.panel("radar", rows: [.sentence("r")])),
    ])

    #expect(glance.panels.map(\.ref) == [PanelRef("radar", in: Home(project))])
  }

  @Test func onlyRowsAWidgetCanDrawAreKept() {
    let glance = Samples.glance([
      .panel(
        Samples.panel(
          "desk",
          rows: [
            .sentence("**Two** left"), .picture(URL(filePath: "/x.png"), link: nil),
            .cells([PanelCell(label: "PE", value: "38")]),
            .list((1...12).map { PanelListItem(title: "line \($0)") }), .items(Samples.items([true, false])),
            .heat([]),
          ]))
    ])

    #expect(
      glance.panels.first?.rows == [
        .sentence("**Two** left"), .cells([PanelCell(label: "PE", value: "38")]),
        .lines((1...8).map { "line \($0)" }),
        .items(section: "today", checks: true, Samples.items([true, false]).items),
      ])
  }

  @Test func aPagedPanelShowsItsFirstPage() {
    let paged = Panel(
      name: "radar", title: "Radar", follow: "radar",
      body: .pages([PanelPage(name: "A", rows: [.sentence("a")]), PanelPage(name: "B", rows: [.sentence("b")])]))

    #expect(Samples.glance([.panel(paged)]).panels.first?.rows == [.sentence("a")])
  }

  @Test func onlyCardsWithADeadlineThatCanStillBeActedOnAreKept() {
    let soon = Samples.card("reply", deadline: Samples.at(minutes: 90))
    let glance = Samples.glance(
      [],
      cards: [
        soon, Samples.card("no deadline", deadline: nil),
        Samples.card("declined", deadline: Samples.at(minutes: 30), place: .declined),
        Samples.card(
          "starting", deadline: Samples.at(minutes: 30), place: .starting(from: .new, message: EntityID())),
        Samples.card("chosen", deadline: Samples.at(minutes: 30), execution: .targetGone("Work")),
      ])

    #expect(glance.deadlines.map(\.id) == [soon.id])
  }

  @Test func anAvatarTooLargeForAWidgetIsLeftOut() {
    #expect(Samples.glance([], avatar: Data(count: Glance.largestAvatar + 1)).avatar == nil)
    #expect(Samples.glance([], avatar: Data(count: 10)).avatar == Data(count: 10))
  }

  @Test func aTickShowsAtOnceOverWhatTheMacLastSaid() {
    let glance = Samples.glance([.panel(Samples.panel("desk", rows: [.items(Samples.items([false, false]))]))])
    var ticked = Samples.items([false, false]).items[1]
    ticked.done = true

    let shown = glance.applying([PanelRef("desk"): [ticked], PanelRef("gone"): [ticked]])

    guard case .items(_, _, let items) = shown.panels.first?.rows.first else {
      Issue.record("no items")
      return
    }
    #expect(items.map(\.done) == [false, true])
  }

  @Test func aGlanceSurvivesTheTripThroughTheSharedFolder() throws {
    let glance = Samples.glance(
      [.panel(Samples.panel("desk", rows: [.items(Samples.items([true])), .prominent(title: "T", subtitle: nil)]))],
      cards: [Samples.card("reply", deadline: Samples.at(minutes: 90))])

    #expect(try Glance.decoded(from: glance.encoded()) == glance)
  }
}
