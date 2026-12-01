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
      .matching(NSPredicate(format: "label CONTAINS %@", "读完 E2B 的快照复盘")).firstMatch
    if !widget.waitForExistence(timeout: 20) {
      attach(springboard.debugDescription, named: "home screen")
      XCTFail("the widget never showed the first panel's items")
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
    let empty = springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.62))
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
    let loci = springboard.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "Loci")).element(
      boundBy: 1)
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

  private func attach(_ text: String, named name: String) {
    let attachment = XCTAttachment(string: text)
    attachment.name = name
    attachment.lifetime = .keepAlways
    add(attachment)
  }
}
