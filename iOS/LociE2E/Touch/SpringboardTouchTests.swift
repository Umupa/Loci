import XCTest

/// What Loci puts outside itself: the panel widget on the home screen, and the countdown and the reply on the
/// Dynamic Island. Played through the home screen, as a person adds and reads them.
final class SpringboardTouchTests: TouchCase {
  private var springboard: XCUIApplication { XCUIApplication(bundleIdentifier: "com.apple.springboard") }

  func test_IP_S24_S27_aPanelWidgetAddedOnTheHomeScreenShowsTheFirstPanel() throws {
    see("今天")
    XCUIDevice.shared.press(.home)
    XCTAssertTrue(springboard.wait(for: .runningForeground, timeout: 10))

    addWidget(size: 1)

    let widget = springboard.descendants(matching: .any)
      .matching(NSPredicate(format: "label CONTAINS %@", "周五 18:00 前回 E2B")).firstMatch
    if !widget.waitForExistence(timeout: 20) {
      attach(springboard.debugDescription, named: "home screen")
      XCTFail("the widget never showed the first panel's items")
    }
  }

  func test_IP_S24_theSmallWidgetHoldsTheFirstItemsAndTheLargeOneTheNextPanelToo() throws {
    see("今天")
    XCUIDevice.shared.press(.home)
    XCTAssertTrue(springboard.wait(for: .runningForeground, timeout: 10))

    addWidget(size: 0)
    XCTAssertTrue(shows("周五 18:00 前回 E2B"), "the small one shows the first items, the pinned one first")
    XCTAssertFalse(shows("今天还有"), "the small one leaves out the sentence when there are items")
    addWidget(size: 2)
    XCTAssertTrue(shows("沙箱雷达"), "the large one goes on to the next panel's title")
  }

  func test_IP_S26_aCircleTickedInTheWidgetReachesTheMacWhenLociNextOpens() throws {
    see("今天")
    XCUIDevice.shared.press(.home)
    XCTAssertTrue(springboard.wait(for: .runningForeground, timeout: 10))
    addWidget(size: 1)
    let line = springboard.descendants(matching: .any)
      .matching(NSPredicate(format: "label CONTAINS %@", "给 CubeSand")).firstMatch
    guard line.waitForExistence(timeout: 20) else {
      attach(springboard.debugDescription, named: "home screen")
      return XCTFail("the widget never showed the item")
    }

    springboard.coordinate(withNormalizedOffset: .zero)
      .withOffset(CGVector(dx: line.frame.minX - 16, dy: line.frame.midY)).tap()

    Thread.sleep(forTimeInterval: 3)
    let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
    shot.name = "ticked in the widget"
    shot.lifetime = .keepAlways
    add(shot)
    XCTAssertNotEqual(try item("2", in: "today")["done"] as? Bool, true, "the Mac waits until Loci opens")
    app.activate()
    try waitForItem("2", in: "today", within: 30) { $0["done"] as? Bool == true }
  }

  func test_IP_S27_editingTheWidgetChoosesWhichPanelItShows() throws {
    see("今天")
    XCUIDevice.shared.press(.home)
    XCTAssertTrue(springboard.wait(for: .runningForeground, timeout: 10))
    addWidget(size: 1)
    let widget = springboard.descendants(matching: .any)
      .matching(NSPredicate(format: "label CONTAINS %@", "今天还有")).firstMatch
    XCTAssertTrue(widget.waitForExistence(timeout: 20), "the widget shows the first panel")

    widget.press(forDuration: 1.6)
    tapAny(["编辑小组件", "Edit Widget"])
    let choice = springboard.buttons.matching(NSPredicate(format: "label IN %@", ["面板", "Panel"])).firstMatch
    XCTAssertTrue(choice.waitForExistence(timeout: 10), "the widget's settings offer a panel")
    choice.tap()
    let radar = springboard.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "沙箱雷达"))
      .firstMatch
    guard radar.waitForExistence(timeout: 30) else {
      attach(springboard.debugDescription, named: "choosing a panel")
      return XCTFail("the widget's settings list no panels")
    }
    radar.tap()
    XCUIDevice.shared.press(.home)

    if !shows("沙箱雷达") {
      attach(springboard.debugDescription, named: "home screen")
      XCTFail("the widget never showed the chosen panel")
    }
  }

  func test_IP_S28_aDeadlineWithinADayShowsOnTheIslandWithTheCompanion() throws {
    see("今天")
    XCUIDevice.shared.press(.home)

    let island = springboard.descendants(matching: .any).matching(
      NSPredicate(format: "label CONTAINS %@ OR identifier CONTAINS %@", Seed.companion, "Loci")
    ).firstMatch
    if !island.waitForExistence(timeout: 20) {
      attach(springboard.debugDescription, named: "home screen")
      XCTFail("no live activity on the island")
    }
  }

  func test_IP_S29_whileTheCompanionAnswersTheIslandSaysItIsThinking() throws {
    send("说久一点")
    see("长回答第 1 句。")
    XCUIDevice.shared.press(.home)
    let top = springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.005))
    top.press(forDuration: 0.1, thenDragTo: top.withOffset(CGVector(dx: 0, dy: 600)))

    let thinking = springboard.descendants(matching: .any)
      .matching(NSPredicate(format: "label CONTAINS %@", "\(Seed.companion) 在想")).firstMatch
    let stack = springboard.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "回信了"))
      .firstMatch
    if !thinking.waitForExistence(timeout: 5), stack.exists { stack.tap() }
    if !thinking.waitForExistence(timeout: 10) {
      attach(springboard.debugDescription, named: "home screen")
      XCTFail("the island never said the companion is thinking")
    }
    XCTAssertFalse(
      springboard.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "长回答")).firstMatch
        .exists, "the island never shows the reply")
  }

  /// Adds Loci's widget to the home screen from the widget gallery, `size` swipes past the small one.
  private func addWidget(size: Int) {
    let empty = springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.76))
    empty.press(forDuration: 1.6)
    let edit = springboard.buttons.matching(NSPredicate(format: "label IN %@", ["Edit", "编辑"])).firstMatch
    if edit.waitForExistence(timeout: 5) {
      edit.tap()
      springboard.buttons.matching(NSPredicate(format: "label IN %@", ["Add Widget", "添加小组件"])).firstMatch.tap()
    }
    let search = springboard.searchFields.firstMatch
    guard search.waitForExistence(timeout: 10) else {
      attach(springboard.debugDescription, named: "editing the home screen")
      return XCTFail("the widget gallery never opened")
    }
    search.tap()
    search.typeText("Loci")
    let loci = springboard.cells.matching(NSPredicate(format: "label == %@", "Loci")).firstMatch
    guard loci.waitForExistence(timeout: 10) else {
      attach(springboard.debugDescription, named: "searching widgets")
      return XCTFail("Loci is not in the widget gallery")
    }
    loci.tap()
    for _ in 0..<size { springboard.swipeLeft() }
    let add = springboard.descendants(matching: .any).matching(
      NSPredicate(format: "label CONTAINS %@ OR label CONTAINS %@", "Add Widget", "添加小组件")
    ).firstMatch
    guard add.waitForExistence(timeout: 10) else {
      attach(springboard.debugDescription, named: "choosing a size")
      return XCTFail("no button adds the widget")
    }
    add.tap()
    let done = springboard.buttons.matching(NSPredicate(format: "label IN %@", ["Done", "完成"])).firstMatch
    if done.waitForExistence(timeout: 5) { done.tap() }
  }

  /// Whether the home screen shows words containing `text` within a while.
  private func shows(_ text: String) -> Bool {
    springboard.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
      .waitForExistence(timeout: 20)
  }

  /// Taps the first element on the home screen labelled one of `labels`.
  private func tapAny(_ labels: [String], file: StaticString = #filePath, line: UInt = #line) {
    let found = springboard.descendants(matching: .any).matching(NSPredicate(format: "label IN %@", labels)).firstMatch
    guard found.waitForExistence(timeout: 10) else {
      attach(springboard.debugDescription, named: "looking for \(labels)")
      return XCTFail("nothing labelled \(labels)", file: file, line: line)
    }
    found.tap()
  }

  private func attach(_ text: String, named name: String) {
    let attachment = XCTAttachment(string: text)
    attachment.name = name
    attachment.lifetime = .keepAlways
    add(attachment)
  }
}
