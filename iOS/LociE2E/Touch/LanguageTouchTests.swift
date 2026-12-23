import XCTest

/// Loci speaks the device's language: opened without being told one, the library is named in it.
final class LanguageTouchTests: TouchCase {
  func test_IP_S14_openedPlainLociNamesItsLibraryInTheDevicesLanguage() throws {
    let english = Locale.preferredLanguages.first?.hasPrefix("en") == true
    let names = english ? ["Library", "All", "Articles", "Podcasts", "Books"] : ["资料库", "全部", "文章", "播客", "书"]

    app.terminate()
    app.launchArguments = []
    app.launch()

    for name in names {
      XCTAssertTrue(
        app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", name)).firstMatch
          .waitForExistence(timeout: 20), "no \(name) on a device in \(Locale.preferredLanguages)")
    }
  }
}
