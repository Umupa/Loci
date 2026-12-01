import XCTest

/// Links and passages shared from Safari into Loci's share extension, and what the app shows of the ones the
/// Mac has not taken yet.
final class ShareTests: ScenarioCase {
  override func setUpWithError() throws {
    try super.setUpWithError()
    try launchPaired()
  }

  override func tearDownWithError() throws {
    try harness.send("take-links")
    try super.tearDownWithError()
  }

  func test_IP_S31_S33_aLinkSharedFromSafariIsInTheMacsLibrary() throws {
    let marker = "loci-e2e=\(Int(Date().timeIntervalSince1970))"
    openInSafari("https://example.com/?\(marker)", showing: "Example Domain")

    try shareThePageToLoci()
    keep()

    try harness.wait(for: "library", within: 40) { items in json(items).contains(marker) ? true : nil }
  }

  func test_IP_S32_aSharedPassageKeepsItsFirstLinkTitledByTheWordsBeforeIt() throws {
    let marker = "loci-e2e-text=\(Int(Date().timeIntervalSince1970))"
    openInSafari(try pageSharing("沙箱冷启动这篇值得读 https://example.com/?\(marker) 晚上看"), showing: "沙箱冷启动")

    try shareThePassageToLoci()

    XCTAssertTrue(safariShows("沙箱冷启动这篇值得读").waitForExistence(timeout: 15), "the card is not titled by the words")
    XCTAssertTrue(safariShows("example.com").exists, "the card does not show the link's site")
    keep()
    try harness.wait(for: "library", within: 40) { items in json(items).contains(marker) ? true : nil }
  }

  func test_IP_S32_aSharedPassageWithoutALinkSaysSoAndKeepsNothing() throws {
    openInSafari(try pageSharing("只是一句话，没有网址"), showing: "只是一句话")

    try shareThePassageToLoci()

    XCTAssertTrue(safariShows("这里没有链接").waitForExistence(timeout: 15), "the card does not say there is no link")
    XCTAssertFalse(safariShows("存进资料库").exists)
  }

  func test_IP_S33_S34_aLinkSharedWhileTheMacIsAwayWaitsAndGoesWhenItIsBack() throws {
    let marker = "loci-e2e-away=\(Int(Date().timeIntervalSince1970))"
    try harness.send("go-offline")
    openInSafari("https://example.com/?\(marker)", showing: "Example Domain")
    try shareThePageToLoci()
    keep()

    app.activate()
    see("1 个链接等着送到 \(Seed.mac)", within: 30)
    try harness.send("go-online")

    try harness.wait(for: "library", within: 60) { items in json(items).contains(marker) ? true : nil }
    XCTAssertTrue(waitForNone("个链接等着送到", within: 20), "the capsule stayed after the link went")
  }

  func test_IP_S34_aLinkTheMacRefusesTurnsAmberAndGoesWhenTriedAgain() throws {
    let marker = "loci-e2e-refused=\(Int(Date().timeIntervalSince1970))"
    try harness.send("refuse-links", ["reason": "the library is full"])
    openInSafari("https://example.com/?\(marker)", showing: "Example Domain")
    try shareThePageToLoci()
    keep()

    app.activate()
    see("1 个链接没存上", within: 30).tap()
    see("Mac 没法收下这个链接")
    see("example.com")
    try harness.send("take-links")
    tapVisible(app.buttons.matching(NSPredicate(format: "label == %@", "再试一次")))

    try harness.wait(for: "library", within: 40) { items in json(items).contains(marker) ? true : nil }
    XCTAssertTrue(waitForNone("个链接没存上", within: 20), "the amber capsule stayed after the link went")
  }

  /// Taps 「存进资料库」 on the card over Safari.
  private func keep() {
    let save = safariShows("存进资料库")
    XCTAssertTrue(save.waitForExistence(timeout: 15), "no 存进资料库 on the card")
    save.tap()
  }

  /// Waits until nothing in the app has `text` in its label.
  private func waitForNone(_ text: String, within timeout: TimeInterval) -> Bool {
    let matches = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text))
    let deadline = Date().addingTimeInterval(timeout)
    while Date() < deadline {
      if matches.count == 0 { return true }
      Thread.sleep(forTimeInterval: 0.5)
    }
    return false
  }
}
