import Foundation
import Testing

@testable import LociMobileUI

struct BackSwipeTests {
  @Test func thePageFollowsTheFingerButNeverPastWhereItBegan() {
    var swipe = BackSwipe()

    swipe.move(by: 60)
    #expect(swipe.offset == 60)
    swipe.move(by: -30)
    #expect(swipe.offset == 0)
  }

  @Test func lettingGoAThirdOfTheWayOffGoesBack() {
    var swipe = BackSwipe()

    swipe.move(by: 100)
    #expect(!swipe.goesBack(predicted: 110, width: 402))
    swipe.move(by: 140)
    #expect(swipe.goesBack(predicted: 150, width: 402))
  }

  @Test func aQuickThrowToTheRightGoesBackFromNearTheEdge() {
    var swipe = BackSwipe()

    swipe.move(by: 40)
    #expect(swipe.goesBack(predicted: 260, width: 402))
    swipe.move(by: 10)
    #expect(!swipe.goesBack(predicted: 260, width: 402))
  }
}
