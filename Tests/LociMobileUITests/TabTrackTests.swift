import Foundation
import Testing

@testable import LociMobileUI

struct TabTrackTests {
  private let track = TabTrack(count: 4, width: 64)

  @Test func theThumbFollowsThePagesPartWayBetweenTwoTabs() {
    #expect(track.offset(at: 0) == 0)
    #expect(track.offset(at: 1.5) == 96)
    #expect(track.offset(at: 3) == 192)
  }

  @Test func pullingPastTheFirstOrLastPageKeepsTheThumbInsideTheCapsule() {
    #expect(track.offset(at: -0.4) == 0)
    #expect(track.offset(at: 3.3) == 192)
  }

  @Test func theTabLitIsThePageMostOnScreen() {
    #expect(track.nearest(to: 0.4) == 0)
    #expect(track.nearest(to: 0.6) == 1)
    #expect(track.nearest(to: 7) == 3)
    #expect(track.nearest(to: -2) == 0)
  }

  @Test func pagesGlidedPastOnTheWayToAFarTabAreNotChosen() {
    var settling = PageSettling(selection: 0)
    settling.began()
    #expect(settling.passed(1) == nil)
    #expect(settling.passed(2) == nil)
    #expect(settling.ended(at: 3) == 3)
    #expect(settling.selection == 3)
  }

  @Test func aPageReachedWithNoScrollUnderWayIsChosenAtOnce() {
    var settling = PageSettling(selection: 0)
    #expect(settling.passed(2) == 2)
    #expect(settling.ended(at: 2) == nil)
  }

  @Test func unvisitedTabsStayUnmountedUntilVisitedAndRemainMountedAfterward() {
    var visited = VisitedTabs(initial: MobileTab.home)
    #expect(visited.isMounted(.home, current: .home))
    #expect(!visited.isMounted(.chat, current: .home))
    #expect(!visited.isMounted(.library, current: .home))
    #expect(!visited.isMounted(.projects, current: .home))

    visited.visit(.projects)
    #expect(visited.isMounted(.projects, current: .projects))
    #expect(visited.isMounted(.home, current: .projects))
    #expect(!visited.isMounted(.chat, current: .projects))
    #expect(!visited.isMounted(.library, current: .projects))
    #expect(visited.isMounted(.projects, current: .home))
  }

  @Test func interactiveDraggingRevealsOnlyOverlappingNeighborTabs() {
    var visited = VisitedTabs(initial: MobileTab.home)
    #expect(!visited.needsReveal(around: 0, in: MobileTab.allCases))
    #expect(visited.needsReveal(around: 0.15, in: MobileTab.allCases))

    visited.reveal(around: 0.15, in: MobileTab.allCases)
    #expect(visited.isMounted(.chat, current: .home))
    #expect(!visited.isMounted(.library, current: .home))
    #expect(!visited.isMounted(.projects, current: .home))
    #expect(!visited.needsReveal(around: 0.15, in: MobileTab.allCases))
  }

  @Test func besideTabsNormalizeChatToHomeAndKeepVisitedTabsMounted() {
    #expect(BesideTab(.chat) == .home)
    #expect(BesideTab(.home) == .home)
    #expect(BesideTab(.library) == .library)
    #expect(BesideTab(.projects) == .projects)

    var visited = VisitedTabs<BesideTab>()
    #expect(visited.isMounted(.projects, current: .projects))
    #expect(!visited.isMounted(.home, current: .projects))

    visited.visit(.projects)
    visited.visit(.home)
    #expect(visited.isMounted(.projects, current: .home))
    #expect(visited.isMounted(.home, current: .home))
    #expect(!visited.isMounted(.library, current: .home))
  }

  @Test func visitedPanelPagesStayMountedAcrossSwitchesAndPruneWhenShrunk() {
    var pages = VisitedPages(initial: 0)
    #expect(pages.isMounted(0, active: 0))
    #expect(!pages.isMounted(1, active: 0))
    #expect(!pages.isMounted(2, active: 0))

    pages.visit(2, count: 3)
    #expect(pages.isMounted(0, active: 2))
    #expect(!pages.isMounted(1, active: 2))
    #expect(pages.isMounted(2, active: 2))
    #expect(pages.isMounted(2, active: 0))

    pages.reconcile(chosen: 2, count: 2)
    #expect(pages.activeIndex(chosen: 2, count: 2) == 1)
    #expect(pages.isMounted(0, active: 1))
    #expect(pages.isMounted(1, active: 1))
    #expect(!pages.isMounted(2, active: 1))
  }
}
