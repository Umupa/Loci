import XCTest

/// Loci speaks the device's language: opened without being told one, its pages are named in it.
final class LanguageTouchTests: TouchCase {
  func test_IP_S14_openedPlainLociNamesItsPagesInTheDevicesLanguage() throws {
    let english = Locale.preferredLanguages.first?.hasPrefix("en") == true
    let names = english ? ["Home", "Chat", "Library", "Projects"] : ["首页", "聊天", "资料", "项目"]

    app.terminate()
    app.launchArguments = []
    app.launch()

    for name in names {
      XCTAssertTrue(
        app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", name)).firstMatch
          .waitForExistence(timeout: 20), "no \(name) in the capsule on a device in \(Locale.preferredLanguages)")
    }
  }
}
