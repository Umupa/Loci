import XCTest

/// Items and list lines under the finger: slid, pressed and written in on the phone, changed on the Mac.
final class RowsTouchTests: TouchCase {
  func test_IP_S20_slidingAnItemRightTicksIt() throws {
    slide(reveal("往右滑就勾上"), by: 120)

    try waitForItem("s1") { $0["done"] as? Bool == true }
    XCTAssertEqual(app.buttons["item.swipes.s1"].label, "取消勾选")
  }

  func test_IP_S20_slidingAnItemLeftPinsItFirst() throws {
    slide(reveal("往左滑就置顶"), by: -120)

    try waitForItem("s2") { $0["pinned"] as? Bool == true }
    let pinned = app.staticTexts["往左滑就置顶"]
    XCTAssertTrue(waitUntil { pinned.frame.minY < self.app.staticTexts["往右滑就勾上"].frame.minY })
  }

  func test_IP_S20_aShortSlideSpringsBackAndChangesNothing() throws {
    slide(reveal("滑一点点不算"), by: 40)

    Thread.sleep(forTimeInterval: 2)
    let item = try item("s3")
    XCTAssertNotEqual(item["done"] as? Bool, true)
    XCTAssertNotEqual(item["pinned"] as? Bool, true)
    XCTAssertEqual(app.buttons["item.swipes.s3"].label, "勾选")
  }

  func test_IP_S20_anItemThatCannotBeTickedOnlyGivesAndTheSlideNeverTurnsThePage() throws {
    slide(reveal("不能勾的一条"), by: 160)

    Thread.sleep(forTimeInterval: 2)
    XCTAssertNotEqual(try item("n1")["done"] as? Bool, true)
    XCTAssertTrue(tab("首页").isSelected)
  }

  func test_IP_S8_tappingTheCircleOfAProposedItemTakesIt() throws {
    reveal("伙伴提议看一眼")

    app.buttons["item.swipes.s4"].tap()

    try waitForItem("s4") { $0["proposed"] as? Bool != true }
  }

  func test_IP_S21_eachReturnAddsAnItemAndAnEmptyReturnClosesTheLine() throws {
    reveal("伙伴提议看一眼")
    let adds = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "添加"))
      .allElementsBoundByIndex
    let below = app.staticTexts["伙伴提议看一眼"].frame.maxY
    let add = try XCTUnwrap(adds.filter { $0.frame.minY > below }.min { $0.frame.minY < $1.frame.minY })
    add.tap()

    let line = focusedField
    XCTAssertTrue(line.waitForExistence(timeout: 5))
    type("手机上加的一条\n", into: line)

    try harness.wait(for: "panels") { json($0).contains("手机上加的一条") ? true : nil }
    see("手机上加的一条")
    XCTAssertTrue(focusedField.exists, "the line stays open for the next item")

    focusedField.typeText("\n")
    XCTAssertTrue(waitUntil { !self.focusedField.exists })
  }

  func test_IP_S9_pinningALineFromItsMenuPutsItFirst() throws {
    reveal("第三条消息").press(forDuration: 1.0)
    app.buttons["置顶"].firstMatch.tap()

    try waitForMark(of: "第三条消息", "pinned")
    XCTAssertTrue(waitUntil { self.app.staticTexts["第三条消息"].frame.minY < self.app.staticTexts["第一条消息"].frame.minY })
  }

  func test_IP_S9_aLineNotWantedAgainFoldsAway() throws {
    reveal("第四条消息").press(forDuration: 1.0)
    app.buttons["不想再看"].firstMatch.tap()

    try waitForMark(of: "第四条消息", "hidden")
    XCTAssertTrue(waitUntil { !self.app.staticTexts["第四条消息"].exists })
  }
}

extension XCTestCase {
  /// Waits until `condition` holds, checking a few times a second.
  func waitUntil(within timeout: TimeInterval = 10, _ condition: @escaping () -> Bool) -> Bool {
    let deadline = Date().addingTimeInterval(timeout)
    while Date() < deadline {
      if condition() { return true }
      Thread.sleep(forTimeInterval: 0.2)
    }
    return condition()
  }
}
