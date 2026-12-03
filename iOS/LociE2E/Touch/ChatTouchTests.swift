import XCTest

/// The chat on the phone: whose bubble is where, a reply growing and being stopped, and the cards in a reply.
final class ChatTouchTests: TouchCase {
  func test_IP_S2_theComposerRisesAboveTheKeyboard() throws {
    let field = try XCTUnwrap(composer())

    field.tap()

    let keyboard = app.keyboards.firstMatch
    XCTAssertTrue(keyboard.waitForExistence(timeout: 5))
    let above = waitUntil { field.frame.maxY <= keyboard.frame.minY + 1 }
    if !above {
      let tree = XCTAttachment(string: app.debugDescription)
      tree.name = "tree"
      tree.lifetime = .keepAlways
      add(tree)
    }
    XCTAssertTrue(above, "the composer at \(field.frame) sits above the keyboard at \(keyboard.frame)")
    XCTAssertTrue(canTap(field))
  }

  func test_IP_S2_returnOnTheSoftKeyboardSends() throws {
    let field = try XCTUnwrap(composer())
    field.tap()

    type("回车就发出去", into: field)
    app.typeText("\n")

    try harness.wait(for: "prompts") { json($0).contains("回车就发出去") ? true : nil }
    see("好的，我记下了。")
    XCTAssertFalse((field.value as? String ?? "").contains("回车就发出去"), "the composer is empty again")
  }

  func test_IP_S2_returnWhileAWordIsBeingComposedPutsItInAndSendsNothing() throws {
    let field = try XCTUnwrap(composer())
    field.tap()
    let keys = app.keyboards.firstMatch
    XCTAssertTrue(keys.waitForExistence(timeout: 5))
    for letter in ["n", "i", "h", "a", "o"] { keys.keys[letter].tap() }
    XCTAssertTrue(
      waitUntil { (self.focusedField.value as? String ?? "").contains("ni") }, "the pinyin is being composed")

    keys.buttons.matching(NSPredicate(format: "identifier == %@ OR label IN %@", "Return", ["确认", "换行", "发送", "send"]))
      .firstMatch.tap()

    XCTAssertTrue(waitUntil { (self.focusedField.value as? String ?? "").contains("nihao") }, "the letters go in")
    XCTAssertFalse(json(try harness.send("prompts")).contains("nihao"), "and nothing is sent")
  }

  func test_IP_S2_linesPastedIntoTheComposerKeepTheirBreak() throws {
    try harness.copy("先做这件\n再做那件")
    let field = try XCTUnwrap(composer())
    field.tap()
    field.press(forDuration: 1.2)
    tapVisible(app.descendants(matching: .any).matching(NSPredicate(format: "label IN %@", ["粘贴", "Paste"])))
    SystemAlert.allowIfShown(in: app)

    XCTAssertTrue(waitUntil { (self.focusedField.value as? String) == "先做这件\n再做那件" }, "both lines are there")
    XCTAssertFalse(json(try harness.send("prompts")).contains("先做这件"), "and nothing is sent")
  }

  func test_IP_S10_yourBubblesAreOnTheRightAndTheCompanionsOnTheLeft() throws {
    send("排版看看")

    let reply = see("好的，我记下了。")
    let mine = app.staticTexts["排版看看"].firstMatch
    XCTAssertGreaterThan(mine.frame.midX, app.frame.width / 2)
    XCTAssertLessThan(reply.frame.midX, app.frame.width / 2)
  }

  func test_IP_S2_S10_aGrowingReplyBreathesAndTheStopButtonEndsIt() throws {
    send("说久一点")
    see("长回答第 1 句。")
    XCTAssertTrue(app.descendants(matching: .any)["正在回答"].exists, "the amber dot at the end of a growing reply")

    tapVisible(app.buttons.matching(identifier: "停下"))

    see("先停在这里。")
    let last = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "长回答第 20 句。")).firstMatch
    XCTAssertFalse(last.waitForExistence(timeout: 20), "the reply ends where it was stopped")
  }

  func test_IP_S11_aLinkOnItsOwnLineIsACardThatOpensThePage() throws {
    send("给我链接和文档")
    let card = see("example.com")

    card.tap()

    let safari = XCUIApplication(bundleIdentifier: "com.apple.mobilesafari")
    XCTAssertTrue(safari.wait(for: .runningForeground, timeout: 15))
    app.activate()
  }

  func test_IP_S11_aDocumentIsACardThatOpensOnAPage() throws {
    send("给我链接和文档")
    let card = see("冷启动笔记")

    card.tap()

    let titles = app.staticTexts.matching(NSPredicate(format: "label == %@", "冷启动笔记"))
    XCTAssertTrue(waitUntil { titles.count >= 2 }, "the document opens over the chat with its title")
    see("快照恢复比冷启动快一个数量级。")
  }
}
