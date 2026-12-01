import XCTest

/// The three pages and the home on top of them: turning pages, the 「+」, the deck and pulling to refresh.
final class HomeTouchTests: TouchCase {
  func test_IP_S1_theCapsuleAndSideSwipesTurnThePages() throws {
    tab("聊天").tap()
    XCTAssertTrue(waitUntil { self.tab("聊天").isSelected })
    tab("项目").tap()
    XCTAssertTrue(waitUntil { self.tab("项目").isSelected })

    swipePage(right: true)
    XCTAssertTrue(waitUntil { self.tab("资料").isSelected })
    swipePage(right: true)
    XCTAssertTrue(waitUntil { self.tab("聊天").isSelected })
    swipePage(right: true)
    XCTAssertTrue(waitUntil { self.tab("首页").isSelected })
    swipePage(right: false, at: onScreen("今天").frame.midY / app.frame.height)
    XCTAssertTrue(waitUntil { self.tab("聊天").isSelected })
  }

  func test_IP_S2_sendingFromTheProjectsPageTurnsToTheChat() throws {
    tab("项目").tap()
    XCTAssertTrue(waitUntil { self.tab("项目").isSelected })

    send("从项目页发的一句")

    XCTAssertTrue(waitUntil { self.tab("聊天").isSelected })
    try harness.wait(for: "conversation") { json($0).contains("从项目页发的一句") ? true : nil }
  }

  func test_IP_S3_thePlusAsksWhatToWatchAndSendsANewPanel() throws {
    tab("聊天").tap()
    app.buttons["新面板"].firstMatch.tap()

    XCTAssertTrue(waitUntil { self.tab("首页").isSelected })
    let field = try XCTUnwrap(composer())
    XCTAssertEqual(field.placeholderValue, "想让 \(Seed.companion) 盯着什么？")
    field.tap()
    type("盯着 Rust 的新版本", into: field)
    tapVisible(app.buttons.matching(identifier: "发送"))

    try harness.wait(for: "prompts") { json($0).contains("盯着 Rust 的新版本") ? true : nil }
  }

  func test_IP_S4_aCardSwipedAsideGoesToTheBackAndComesRoundAgain() throws {
    let stamp = Int(Date().timeIntervalSince1970) % 100_000
    let what = "滑走的卡片 \(stamp)"
    try harness.send("add-card", ["what": what, "question": "要滑走吗 \(stamp)？"])
    let top = see(what)
    XCTAssertTrue(waitUntil { self.canTap(top) })
    let count = try XCTUnwrap((try harness.send("next-ups") as? [Any])?.count)

    let deck = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: top.frame.midX, dy: top.frame.midY))
    swipeLeft(at: deck)
    XCTAssertTrue(waitUntil { !self.canTap(top) }, "the swiped card left the top")

    for _ in 1..<count { swipeLeft(at: deck) }
    XCTAssertTrue(waitUntil { self.canTap(top) }, "after the last card the first comes round again")
  }

  func test_IP_S6_pullingHomeDownAsksForEveryPanelToBeRefreshed() throws {
    let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.2))
    start.press(
      forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: 420)), withVelocity: 600,
      thenHoldForDuration: 0.5)

    try harness.wait(for: "asked-refreshes", within: 30) { names in
      let asked = Set((names as? [String]) ?? [])
      return asked.isSuperset(of: ["kinds", "swipes", "lines", "today"]) ? true : nil
    }
  }

  func test_IP_S22_aPanelHeldAndDroppedOnAnotherGoesBeforeItOnlyOnThePhone() throws {
    let middle = reveal("滑一点点不算")
    settle(middle, atTop: 0.4)
    XCTAssertEqual(middle.frame.midY / app.frame.height, 0.4, accuracy: 0.1, "the drop lands well clear of the edges")
    let held = onScreen("几条消息")

    held.press(forDuration: 1.0, thenDragTo: middle, withVelocity: 300, thenHoldForDuration: 0.6)

    XCTAssertTrue(linesMovedUp(), "the panel dropped on another now follows the one that was before its target")
    try harness.wait(for: "column") { column -> Bool? in
      let order = ((column as? [String: Any])?["order"] as? [String]) ?? []
      guard let lines = order.firstIndex(of: "lines"), let swipes = order.firstIndex(of: "swipes") else { return nil }
      return swipes < lines ? true : nil
    }

    app.terminate()
    app.launch()
    XCTAssertTrue(app.staticTexts[Seed.homePanel].waitForExistence(timeout: 30))
    XCTAssertTrue(linesMovedUp(), "the phone keeps its order when Loci opens again")
  }

  /// Whether 「几条消息」 now comes right after 「每一种行」, ahead of 「滑一滑」 that used to sit between them.
  private func linesMovedUp() -> Bool {
    let kinds = app.staticTexts["每一种行"]
    let lines = app.staticTexts["几条消息"]
    let swipes = app.staticTexts["滑一滑"]
    reveal(lines)
    return waitUntil {
      kinds.exists && lines.exists && kinds.frame.minY < lines.frame.minY
        && !(swipes.exists && swipes.frame.minY < lines.frame.minY)
    }
  }

  private func swipeLeft(at point: XCUICoordinate) {
    point.press(
      forDuration: 0.05, thenDragTo: point.withOffset(CGVector(dx: -220, dy: 0)), withVelocity: 1_200,
      thenHoldForDuration: 0)
    Thread.sleep(forTimeInterval: 0.6)
  }

  /// Swipes across the page at `height`, a share of the screen's, from left to right when `right`. On the home,
  /// rows of items take a sideways slide for themselves, so it goes along a panel's title.
  private func swipePage(right: Bool, at height: CGFloat = 0.45) {
    let from = app.coordinate(withNormalizedOffset: CGVector(dx: right ? 0.15 : 0.85, dy: height))
    from.press(
      forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: right ? 260 : -260, dy: 0)),
      withVelocity: 1_200, thenHoldForDuration: 0)
  }
}
