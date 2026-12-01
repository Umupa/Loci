import XCTest

/// Pairing a freshly installed app with the Mac by pasting its invite. `script/ios-e2e` runs this class first,
/// alone, on a new install; the other classes find the app paired.
final class PairingTests: ScenarioCase {
  func test1_IP_S17_withoutACameraPastingIsTheWayIn() {
    app.launch()

    XCTAssertTrue(app.buttons["粘贴邀请链接"].waitForExistence(timeout: 15))
    XCTAssertFalse(app.otherElements["取景"].exists)
  }

  func test2_IP_S16_pastingSomethingElseSaysItIsNotAnInvite() throws {
    app.launch()
    XCTAssertTrue(app.buttons["粘贴邀请链接"].waitForExistence(timeout: 15))

    try paste("https://example.com/not-an-invite")

    see("这不是邀请链接")
  }

  func test3_IP_S15_aPastedInvitePairsAndOpensHome() throws {
    app.launch()
    XCTAssertTrue(app.buttons["粘贴邀请链接"].waitForExistence(timeout: 15))

    try paste(try harness.firstInvite)

    see(Seed.homePanel, within: 40)
    try harness.wait(for: "phones") { ($0 as? [String])?.isEmpty == false ? true : nil }
    SystemAlert.allowIfShown(in: app, within: 10)
  }
}
