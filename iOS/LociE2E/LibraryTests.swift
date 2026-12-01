import XCTest

/// The Mac's library on the phone: reading and listening go through the relay, and what is done is kept on the
/// Mac; what was downloaded opens with the Mac gone.
final class LibraryTests: ScenarioCase {
  static let article = "沙箱的冷启动"
  static let podcast = "沙箱是 agent 的新操作系统"
  static let book = "吶喊"

  override func setUpWithError() throws {
    try super.setUpWithError()
    try harness.send("go-online")
    try launchPaired()
    turn(to: "资料")
  }

  func test_IP_S43_theLibraryListsArticlesPodcastsAndBooks() {
    see(Self.article)
    see(Self.podcast)
    see(Self.book)
  }

  func test_IP_S45_S46_aHighlightMadeOnThePhoneIsOnTheMac() throws {
    see(Self.article).tap()
    let passage = see("第 2 段")

    passage.press(forDuration: 1.2)
    let highlight = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "划线")).firstMatch
    XCTAssertTrue(highlight.waitForExistence(timeout: 5), "no 划线 in the menu")
    highlight.tap()

    try harness.wait(for: "notes", ["title": Self.article]) { notes in (notes as? [Any])?.isEmpty == false ? true : nil
    }
  }

  func test_IP_S49_S50_aPodcastPlaysThroughTheRelayAndTheMacKeepsWhereItGot() throws {
    see(Self.podcast).tap()
    let play = app.buttons["播放"].firstMatch
    XCTAssertTrue(play.waitForExistence(timeout: 10), "no player")

    play.tap()
    Thread.sleep(forTimeInterval: 8)
    app.buttons["暂停"].firstMatch.tap()

    try harness.wait(for: "reading-state", ["title": Self.podcast], within: 30) { state in
      Self.seconds(in: state).map { $0 >= 3 ? true : nil } ?? nil
    }
  }

  func test_IP_S51_whatWasDownloadedOpensWithTheMacOffline() throws {
    download(Self.article)
    download(Self.podcast)

    try harness.send("go-offline")
    app.terminate()
    app.launch()
    XCTAssertTrue(app.staticTexts[Seed.homePanel].waitForExistence(timeout: 30))
    see("Studio 离线", within: 60)
    turn(to: "资料")

    see(Self.article).tap()
    see("第 2 段")
    tapVisible(app.buttons.matching(NSPredicate(format: "label == %@", "返回")))
    let paragraph = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "第 2 段")).firstMatch
    XCTAssertTrue(paragraph.waitForNonExistence(timeout: 5), "the reader did not close")

    see(Self.podcast).tap()
    let play = app.buttons.matching(NSPredicate(format: "label == %@", "播放")).firstMatch
    if play.waitForExistence(timeout: 3) { play.tap() }
    let played = app.descendants(matching: .any).matching(NSPredicate(format: "label MATCHES %@", "0:0[3-9]"))
      .firstMatch
    XCTAssertTrue(played.waitForExistence(timeout: 15), "the downloaded podcast does not play")
  }

  /// How far into the media the Mac says it was listened to, from its `#t=` position.
  static func seconds(in state: Any) -> Double? {
    guard let position = (state as? [String: Any])?["position"] as? String,
      let range = position.range(of: "#t=")
    else { return nil }
    return Double(position[range.upperBound...].prefix { $0.isNumber || $0 == "." })
  }

  /// Long-presses the row of `title`, chooses 「下载」, and waits for its downloaded mark.
  private func download(_ title: String, file: StaticString = #filePath, line: UInt = #line) {
    turn(to: "资料", file: file, line: line)
    see(title, file: file, line: line).press(forDuration: 1.2)
    tapVisible(app.buttons.matching(identifier: "下载"), file: file, line: line)
    let kept = app.descendants(matching: .any).matching(
      NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", title, "已下载")
    ).firstMatch
    XCTAssertTrue(kept.waitForExistence(timeout: 60), "\(title) never finished downloading", file: file, line: line)
  }
}
