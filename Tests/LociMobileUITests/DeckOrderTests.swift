import Foundation
import LociModel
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

struct DeckChoiceTests {
  static func card(_ place: NextUp.Place) -> NextUp {
    NextUp(
      id: EntityID(), home: .chat, key: "e2b", kind: .ask(question: "怎么回 E2B？"), what: "E2B 回信", version: 3,
      place: place, execution: .waiting, shownAt: Timestamp(Date()), createdAt: Timestamp(Date()), deadline: nil,
      feedback: nil)
  }

  @Test func theCardsChoicesAreTheMacs() throws {
    let card = Self.card(.new)
    #expect(DeckChoice.keep.choice(for: card) == .keep)
    #expect(DeckChoice.inAnHour.choice(for: card) == .later(.after(minutes: 60)))
    #expect(DeckChoice.tonight.choice(for: card) == .later(.next(try #require(TimeOfDay(hour: 20, minute: 0)))))
    #expect(DeckChoice.tomorrow.choice(for: card) == .later(.next(try #require(TimeOfDay(hour: 9, minute: 0)))))
    #expect(DeckChoice.decline.choice(for: card) == .decline)
  }

  @Test func keepingAKeptCardPutsItBackAsNew() {
    #expect(DeckChoice.keep.choice(for: Self.card(.kept)) == .restore)
  }
}
