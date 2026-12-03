import XCTest

/// The menu a held next-up card offers beyond what reaches the Mac: keeping a card, and taking back what was done
/// with one while its line is still above the composer.
final class DeckTouchTests: TouchCase {
  func test_IP_S23_aDeclinedCardComesBackWithUndoAndTheLineGoesAway() throws {
    let card = try addCard("undo")
    front(card.what).press(forDuration: 1.0)
    app.buttons["不要"].firstMatch.tap()
    see("这一条不会再出现")
    try waitForPlace(of: card.key) { $0 == "declined" }

    app.buttons["撤回"].firstMatch.tap()

    front(card.what)
    try waitForPlace(of: card.key) { $0 != "declined" }
    XCTAssertTrue(waitUntil { !self.app.staticTexts["这一条不会再出现"].exists })
    front(card.what).press(forDuration: 1.0)
    app.buttons["不要"].firstMatch.tap()
    try waitForPlace(of: card.key) { $0 == "declined" }
  }

  func test_IP_S23_theLineAboveTheComposerGoesAwayByItself() throws {
    let card = try addCard("fade")
    front(card.what).press(forDuration: 1.0)

    app.buttons["不要"].firstMatch.tap()

    let line = see("这一条不会再出现")
    XCTAssertTrue(waitUntil(within: 8) { !line.exists }, "the line goes after about four seconds")
  }

  func test_IP_S23_aKeptCardOffersToStopKeepingIt() throws {
    let card = try addCard("keep")
    front(card.what).press(forDuration: 1.0)

    app.buttons["留着"].firstMatch.tap()
    try waitForPlace(of: card.key) { $0 == "kept" }
    Thread.sleep(forTimeInterval: 2)
    front(card.what).press(forDuration: 1.0)

    XCTAssertTrue(app.buttons["不再留着"].firstMatch.waitForExistence(timeout: 5))
  }

  /// The card saying `what`, brought to the front of the deck by swiping the ones before it aside.
  @discardableResult
  private func front(_ what: String, file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
    let card = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", what))
    let deck = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.28))
    let start = Date()
    while Date().timeIntervalSince(start) < 40 {
      if let shown = card.allElementsBoundByIndex.first(where: { self.canTap($0) }) { return shown }
      if Date().timeIntervalSince(start) > 5 {
        deck.press(
          forDuration: 0.05, thenDragTo: deck.withOffset(CGVector(dx: -220, dy: 0)), withVelocity: 1_200,
          thenHoldForDuration: 0)
      }
      Thread.sleep(forTimeInterval: 0.8)
    }
    XCTFail("the card saying \(what) never came to the front", file: file, line: line)
    return card.firstMatch
  }

  /// A new question card on the Mac, newest so on top of the deck.
  private func addCard(_ name: String) throws -> (what: String, key: String) {
    let stamp = Int(Date().timeIntervalSince1970) % 100_000
    let what = "触摸卡片 \(name) \(stamp)"
    let card = try harness.send("add-card", ["what": what, "question": "要处理 \(name) \(stamp) 吗？"]) as? [String: Any]
    return (what, card?["key"] as? String ?? "")
  }

  private func waitForPlace(of key: String, _ match: @escaping (String) -> Bool) throws {
    try harness.wait(for: "cards") { cards in
      let card = (cards as? [[String: Any]])?.first { $0["key"] as? String == key }
      let place = (card?["place"] as? [String: Any])?.keys.first ?? ""
      return match(place) ? place : nil
    }
  }
}
