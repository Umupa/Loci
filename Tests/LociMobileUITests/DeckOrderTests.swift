import Testing

@testable import LociMobileUI

struct DeckOrderTests {
  @Test func swipingPastTheLastCardBringsTheFirstBackToTheFront() {
    var order = DeckOrder(count: 3)
    order.next()
    order.next()
    order.next()
    #expect(order.front == 0)
  }

  @Test func swipingBackFromTheFirstCardBringsTheLastToTheFront() {
    var order = DeckOrder(count: 3)
    order.previous()
    #expect(order.front == 2)
  }

  @Test func theCardSentToTheBackLiesDeepestBehindTheNewFront() {
    var order = DeckOrder(count: 3)
    order.next()
    #expect(order.depth(of: 1) == 0)
    #expect(order.depth(of: 2) == 1)
    #expect(order.depth(of: 0) == 2)
  }

  @Test func anEmptyDeckStaysStillWhenSwiped() {
    var order = DeckOrder(count: 0)
    order.next()
    #expect(order.front == 0)
  }
}
