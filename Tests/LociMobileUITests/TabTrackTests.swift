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
}
