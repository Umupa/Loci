import XCTest

/// The phone while the Mac cannot be reached: what it has stays readable, and a bar at the foot says the Mac is
/// offline until it comes back.
final class OfflineTouchTests: TouchCase {
  func test_IP_S13_offlineTheBarSaysSoAndWhatWasLoadedStaysReadable() throws {
    see("沙箱的冷启动")

    try harness.send("go-offline")

    see("\(Seed.mac) 离线", within: 60)
    XCTAssertTrue(app.staticTexts["沙箱的冷启动"].exists, "what the phone has stays readable")

    try harness.send("go-online")
    XCTAssertTrue(waitUntil(within: 60) { !self.app.staticTexts["\(Seed.mac) 离线"].exists })
  }
}
