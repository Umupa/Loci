import XCTest

/// The iPad: the library stays in the left column beside the open reading pane, and a hardware keyboard drives it.
final class PadTouchTests: TouchCase {
  override func setUpWithError() throws {
    try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "an iPad's scenario")
    XCUIDevice.shared.orientation = .portrait
    try super.setUpWithError()
  }

  override func tearDownWithError() throws {
    try super.tearDownWithError()
    XCUIDevice.shared.orientation = .portrait
  }

  func test_IP_S37_wideTheLibraryStaysLeftOfTheReadingPane() throws {
    XCTAssertGreaterThanOrEqual(app.frame.width, 720)
    let article = see("沙箱的冷启动")
    XCTAssertLessThan(article.frame.midX, app.frame.width * 0.5, "the library is in the left column")

    article.tap()

    let text = see("第 1 段")
    XCTAssertGreaterThan(text.frame.midX, app.frame.width * 0.4, "the article opens in the right column")
    XCTAssertTrue(app.staticTexts["沙箱的冷启动"].exists, "the library stays open on the left")
  }

  func test_IP_S42_commandFFocusesLibrarySearch() throws {
    app.typeKey("f", modifierFlags: .command)

    XCTAssertTrue(waitUntil { self.focusedField.exists })
  }

  func test_IP_S42_commandBracketClosesTheReadingPane() throws {
    see("沙箱的冷启动").tap()
    let text = see("第 1 段")

    app.typeKey("[", modifierFlags: .command)

    XCTAssertTrue(waitUntil { !text.exists })
  }

  func test_IP_S42_commandCommaOpensSettings() throws {
    app.typeKey(",", modifierFlags: .command)

    see(Seed.mac)
  }
}
