import XCTest

/// Pairing a freshly installed app with the Mac by pasting its invite, after the invites that cannot pair and a
/// share made before pairing. `script/ios-e2e` runs this class first, alone, on a new install; the other
/// classes find the app paired.
final class PairingTests: ScenarioCase {
  override func setUpWithError() throws {
    try super.setUpWithError()
    app.launch()
    XCTAssertTrue(app.buttons["粘贴邀请链接"].waitForExistence(timeout: 15))
  }

  func test1_IP_S17_withoutACameraPastingIsTheWayIn() {
    XCTAssertFalse(app.otherElements["取景"].exists)
  }

  func test2_IP_S16_pastingSomethingElseSaysItIsNotAnInvite() throws {
    try paste("https://example.com/not-an-invite")

    see("这不是邀请链接")
  }

  func test3_IP_S16_anInviteKeptTooLongSaysItExpired() throws {
    try paste(try harness.send("expired-invite") as? String ?? "")

    see("这个邀请已过期")
  }

  func test4_IP_S16_anInviteAnotherPhoneUsedSaysItWasUsed() throws {
    try paste(try harness.send("used-invite") as? String ?? "")

    see("这个邀请已被使用", within: 40)
  }

  func test5_IP_S16_anInviteToAMacOffTheRelaySaysItCannotBeReached() throws {
    let invite = try harness.send("invite") as? String ?? ""
    try harness.send("go-offline")

    try paste(invite)

    see("连不上那台 Mac", within: 60)
  }

  func test6_IP_S18_aMacFromBeforePhonesNeedsUpdating() throws {
    try paste(try harness.send("older-mac-invite") as? String ?? "")

    see("那台 Mac 上的 Loci 需要更新", within: 40)
    XCTAssertFalse(app.staticTexts["连不上那台 Mac"].exists)
  }

  func test7_IP_S35_aLinkSharedBeforePairingIsNotKept() throws {
    openInSafari("https://example.com/?loci-e2e-unpaired", showing: "Example Domain")

    try shareThePageToLoci()

    XCTAssertTrue(safariShows("先在 Loci 里连上 Mac").waitForExistence(timeout: 15), "the card does not ask to pair")
    XCTAssertFalse(safariShows("存进资料库").exists)
    XCTAssertFalse(safariShows("为什么存它").exists)
  }

  func test8_IP_S15_aPastedInvitePairsAndOpensLibrary() throws {
    try paste(try harness.send("invite") as? String ?? "")

    see(Seed.libraryTitle, within: 40)
    try harness.wait(for: "phones") { ($0 as? [String])?.isEmpty == false ? true : nil }
    SystemAlert.allowIfShown(in: app, within: 20)
  }
}
