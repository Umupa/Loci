import LociModel
import Testing

@testable import LociUI

@MainActor
@Suite(.serialized, .onStage)
struct BackSnapshots {
  /// UI-S29: settings reached from an article show the way back in the corner.
  @Test(arguments: Snapshot.Appearance.allCases)
  func settingsReachedFromAnArticle(appearance: Snapshot.Appearance) async throws {
    let library = try SampleLibrary()
    let window = WindowState(place: .library(.article), pages: [.item(library.article.id)])
      .going(to: .settings(.models))
    try await LibrarySnapshots.shoot("back-settings", library, at: window, appearance: appearance)
  }
}
