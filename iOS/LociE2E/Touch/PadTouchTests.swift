import XCTest

/// The iPad: the layout follows the window's width, the conversation stays on the right, and a hardware
/// keyboard drives it. Played on an iPad, upright (about 1030 points wide) and on its side (about 1370).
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

  func test_IP_S37_besideThePanelsTheCapsuleLeavesOutTheChatAndTheConversationStays() throws {
    XCTAssertGreaterThanOrEqual(app.frame.width, 720)
    XCTAssertLessThan(app.frame.width, 1180)

    XCTAssertTrue(tab("资料").exists)
    XCTAssertFalse(app.buttons["聊天"].exists)
    let field = try XCTUnwrap(composer())
    XCTAssertGreaterThan(field.frame.minX, app.frame.width * 0.4, "the composer is only on the conversation's side")
    XCTAssertEqual(columns(of: panelTitles()), 1)
  }

  func test_IP_S37_askingAboutALineQuotesItOnTheRightWithoutTurningThePage() throws {
    reveal(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "#2391")).firstMatch)
      .press(forDuration: 1.0)
    tapVisible(app.buttons.matching(identifier: "问 \(Seed.companion)"))

    let drop = app.buttons["去掉引用"]
    XCTAssertTrue(drop.waitForExistence(timeout: 5))
    XCTAssertGreaterThan(drop.frame.minX, app.frame.width * 0.4)
    XCTAssertTrue(tab("首页").isSelected)
    drop.tap()
    XCTAssertTrue(waitUntil { !drop.exists })
  }

  func test_IP_S38_wideThePanelsTakeTwoColumnsUnderADeckAcrossBoth() throws {
    turnSideways()

    XCTAssertEqual(columns(of: panelTitles()), 2)
  }

  func test_IP_S39_wideAProjectOpensWithItsPanelsLeftAndItsConversationRight() throws {
    turnSideways()
    tab("项目").tap()
    onScreen("沙箱调研").tap()

    let finding = see("调研发现")
    XCTAssertLessThan(finding.frame.midX, app.frame.width * 0.6)
    let field = try XCTUnwrap(composer())
    XCTAssertGreaterThan(field.frame.minX, app.frame.width * 0.5)

    let edge = app.coordinate(withNormalizedOffset: CGVector(dx: 0.005, dy: 0.5))
    edge.press(
      forDuration: 0.05, thenDragTo: edge.withOffset(CGVector(dx: 300, dy: 0)), withVelocity: 900,
      thenHoldForDuration: 0)
    XCTAssertTrue(waitUntil { !finding.exists }, "a swipe in from the left edge goes back")
  }

  func test_IP_S40_wideAnOpenedPanelIsASheetThatATapBesideOrEscapeCloses() throws {
    turnSideways()
    expand("每一种行")
    let words = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "组合今天")).firstMatch
    XCTAssertLessThanOrEqual(words.frame.width, 880)

    app.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.5)).tap()
    XCTAssertTrue(waitUntil { !self.app.buttons["收起"].exists }, "a tap beside the sheet closes it")

    expand("每一种行")
    app.typeKey(XCUIKeyboardKey.escape, modifierFlags: [])
    XCTAssertTrue(waitUntil { !self.app.buttons["收起"].exists }, "Escape closes it")
  }

  func test_IP_S42_commandNumbersTurnThePagesAndCommandTwoWritesInTheConversation() throws {
    app.typeKey("3", modifierFlags: .command)
    XCTAssertTrue(waitUntil { self.tab("资料").isSelected })
    app.typeKey("4", modifierFlags: .command)
    XCTAssertTrue(waitUntil { self.tab("项目").isSelected })
    app.typeKey("1", modifierFlags: .command)
    XCTAssertTrue(waitUntil { self.tab("首页").isSelected })

    app.typeKey("2", modifierFlags: .command)
    XCTAssertTrue(waitUntil { self.writing })
  }

  func test_IP_S42_returnSendsAndShiftReturnBreaksTheLine() throws {
    app.typeKey("l", modifierFlags: .command)
    let field = try XCTUnwrap(composer())
    XCTAssertTrue(waitUntil { self.writing })

    field.typeText("第一行")
    app.typeKey(XCUIKeyboardKey.return, modifierFlags: .shift)
    app.typeText("第二行")
    XCTAssertTrue((focusedField.value as? String ?? "").contains("\n"), "Shift-Return breaks the line")
    app.typeKey(XCUIKeyboardKey.return, modifierFlags: [])

    try harness.wait(for: "conversation") { json($0).contains("第一行\\n第二行") ? true : nil }
  }

  func test_IP_S42_commandPeriodStopsTheReply() throws {
    send("说久一点")
    see("长回答第 1 句。")

    app.typeKey(".", modifierFlags: .command)

    see("先停在这里。")
  }

  func test_IP_S42_commandNStartsTheConversationOverWithADivider() throws {
    send("先说一句再重新开始")
    see("好的，我记下了。")

    app.typeKey("n", modifierFlags: .command)

    see("新对话")
  }

  func test_IP_S42_commandRRefreshesThePanels() throws {
    app.typeKey("r", modifierFlags: .command)

    try harness.wait(for: "asked-refreshes", within: 30) { names in
      ((names as? [String]) ?? []).contains("kinds") ? true : nil
    }
  }

  func test_IP_S42_commandBracketGoesBackFromAProject() throws {
    tab("项目").tap()
    let finding = app.staticTexts["调研发现"]
    onScreen("沙箱调研").tap()
    XCTAssertTrue(finding.waitForExistence(timeout: 15))

    app.typeKey("[", modifierFlags: .command)

    XCTAssertTrue(waitUntil { !finding.exists })
  }

  func test_IP_S42_commandShiftNAsksForANewPanel() throws {
    app.typeKey("n", modifierFlags: [.command, .shift])

    XCTAssertTrue(waitUntil { self.composer(within: 0.5)?.placeholderValue == "想让 \(Seed.companion) 盯着什么？" })
  }

  private func turnSideways() {
    XCUIDevice.shared.orientation = .landscapeLeft
    XCTAssertTrue(waitUntil { self.app.frame.width >= 1180 }, "the window is wide on its side")
  }

  /// The titles of the home's panels on screen.
  private func panelTitles() -> [XCUIElement] {
    ["今天", "沙箱雷达", "沙箱赛道", "每一种行", "滑一滑", "几条消息"].map { app.staticTexts[$0] }.filter { $0.exists }
  }

  /// How many columns `elements` stand in, by where they start; a title with a source's icon starts a little in.
  private func columns(of elements: [XCUIElement]) -> Int {
    Set(elements.map { Int($0.frame.minX / 200) }).count
  }

  /// Whether the composer has the keyboard.
  private var writing: Bool {
    focusedField.exists && (focusedField.placeholderValue ?? "").contains(Seed.companion)
  }
}
