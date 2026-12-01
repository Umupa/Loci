import XCTest

/// The phone while the Mac cannot be reached: what it has stays readable, and nothing that would change the Mac
/// can be touched.
final class OfflineTouchTests: TouchCase {
  func test_IP_S13_offlineTheComposerSaysSoAndNothingChangesTheMac() throws {
    reveal("往右滑就勾上")

    try harness.send("go-offline")

    see("Studio 离线", within: 60)
    XCTAssertNil(composer(within: 1))
    XCTAssertTrue(app.staticTexts["往右滑就勾上"].exists, "what the phone has stays readable")
    XCTAssertFalse(app.buttons["新面板"].firstMatch.isEnabled)
    XCTAssertFalse(app.buttons["item.swipes.s1"].isEnabled)

    slide(app.staticTexts["往右滑就勾上"], by: 120)
    reveal("第二条消息").press(forDuration: 1.0)
    XCTAssertFalse(app.buttons["不想再看"].waitForExistence(timeout: 2), "no menu while offline")

    try harness.send("go-online")
    XCTAssertTrue(waitUntil(within: 60) { self.composer(within: 0.5) != nil })
    XCTAssertNotEqual(try item("s1")["done"] as? Bool, true)
  }
}
