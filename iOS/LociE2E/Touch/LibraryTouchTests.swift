import XCTest

/// The library by hand: searching it, a highlight's card, turning a book's pages, and the player's controls.
final class LibraryTouchTests: TouchCase {
  private let article = "沙箱的冷启动"
  private let podcast = "沙箱是 agent 的新操作系统"
  private let book = "吶喊"

  override func setUpWithError() throws {
    try super.setUpWithError()
    turn(to: "资料")
  }

  func test_IP_S44_searchingListsTheHitsAndOpensTheItemAtTheSentence() throws {
    let search = app.descendants(matching: .any).matching(NSPredicate(format: "placeholderValue == %@", "搜索资料库"))
      .firstMatch
    XCTAssertTrue(search.waitForExistence(timeout: 10))
    search.tap()
    type("restore", into: search)

    see("restore").tap()

    let sentence = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "Sandbox.restore"))
    XCTAssertTrue(waitUntil(within: 15) { sentence.allElementsBoundByIndex.contains { self.canTap($0) } })
  }

  func test_IP_S47_tappingAHighlightRaisesItsCardWhichDeletesIt() throws {
    let before = try notes(on: article)
    see(article).tap()
    see("第 1 段")
    let spot = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3))
    spot.press(forDuration: 1.2)
    let menu = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "问 \(Seed.companion)"))
    XCTAssertTrue(menu.firstMatch.waitForExistence(timeout: 5), "the menu asks the companion by name")
    tapVisible(app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "划线")))
    try harness.wait(for: "notes", ["title": article]) { notes in (notes as? [Any])?.count == before + 1 ? true : nil }

    spot.tap()

    XCTAssertTrue(app.buttons["问 \(Seed.companion)"].firstMatch.waitForExistence(timeout: 10), "the card asks")
    XCTAssertTrue(app.descendants(matching: .any)["写下想法"].firstMatch.exists, "the card takes a thought")
    tapVisible(app.buttons.matching(identifier: "删除划线"))
    try harness.wait(for: "notes", ["title": article]) { notes in (notes as? [Any])?.count == before ? true : nil }
  }

  func test_IP_S48_tappingTheRightOfABookTurnsItsPagesAndTheMacKeepsWhere() throws {
    let before = position(of: book)
    see(book).tap()
    let right = app.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5))
    Thread.sleep(forTimeInterval: 2)

    for _ in 0..<3 {
      right.tap()
      Thread.sleep(forTimeInterval: 0.6)
    }
    tapVisible(app.buttons.matching(NSPredicate(format: "label == %@", "返回")))

    try harness.wait(for: "reading-state", ["title": book], within: 30) { state in
      let now = (state as? [String: Any])?["position"] as? String
      return now != nil && now != before ? true : nil
    }
  }

  func test_IP_S49_theSkipButtonsMoveFifteenSecondsAndTheSpeedChanges() throws {
    see(podcast).tap()
    let control = app.buttons.matching(NSPredicate(format: "label IN %@", ["播放", "暂停"])).firstMatch
    XCTAssertTrue(control.waitForExistence(timeout: 10), "no player")
    if control.label == "播放" { control.tap() }
    XCTAssertTrue(app.buttons["暂停"].firstMatch.waitForExistence(timeout: 20), "the episode plays")
    let elapsed = app.staticTexts.matching(NSPredicate(format: "label MATCHES %@", "0:[0-9][0-9]")).firstMatch

    app.buttons["前进 15 秒"].firstMatch.tap()
    XCTAssertTrue(waitUntil { self.seconds(elapsed.label) >= 15 }, "forward skips fifteen seconds")
    app.buttons["后退 15 秒"].firstMatch.tap()
    XCTAssertTrue(waitUntil { self.seconds(elapsed.label) < 15 }, "back skips fifteen seconds")

    let speed = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "倍速")).firstMatch
    let was = speed.value as? String ?? speed.label
    speed.tap()
    XCTAssertTrue(waitUntil { (speed.value as? String ?? speed.label) != was }, "the speed changes")
  }

  private func notes(on title: String) throws -> Int {
    (try harness.send("notes", ["title": title]) as? [Any])?.count ?? 0
  }

  private func position(of title: String) -> String? {
    (try? harness.send("reading-state", ["title": title]) as? [String: Any])?["position"] as? String
  }

  private func seconds(_ label: String) -> Int {
    let parts = label.split(separator: ":").compactMap { Int($0) }
    return parts.count == 2 ? parts[0] * 60 + parts[1] : -1
  }
}
