import Foundation
import LociModel
import LociStore
import Testing

@testable import LociHost

/// RS-S2, RS-S3: resetting leaves an empty library while preserving settings.
@Suite(.timeLimit(.minutes(1)))
struct ResetScenarioTests {
  @Test func aHostStartedAfterAResetHasNoItems() async throws {
    let place = Place()
    defer { place.remove() }
    let world = TestWorld()
    let first = try await LocalHost.start(root: place.root, database: place.database, environment: world.environment)
    _ = try await first.run(AddTextItem(fileName: "borg.md", text: "# Borg"))

    try await first.reset()
    let next = try await LocalHost.start(root: place.root, database: place.database, environment: world.environment)
    let items = try await next.run(ListItems())
    await next.close()

    #expect(items.isEmpty)
  }

  @Test func theChosenSettingsAreKept() async throws {
    let place = Place()
    defer { place.remove() }
    let world = TestWorld()
    let first = try await LocalHost.start(root: place.root, database: place.database, environment: world.environment)
    _ = try await first.run(SetSpeechModel(.small))

    try await first.reset()
    let next = try await LocalHost.start(root: place.root, database: place.database, environment: world.environment)
    let setup = try await next.run(ReadMediaSetup())
    await next.close()

    #expect(setup.speechModel == .small)
  }
}
