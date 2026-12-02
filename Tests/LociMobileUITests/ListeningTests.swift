import Foundation
import LociModel
import Testing

@testable import LociMobileUI

@MainActor
struct ListeningTests {
  @Test func anEpisodeTheMacCannotHandOverSaysItCannotPlay() async throws {
    let episode = try Item(id: EntityID(), kind: .audio(duration: .seconds(60)), title: "e")
    let listening = Listening(host: UnreachableEpisodeHost())
    await listening.listen(to: episode)
    #expect(listening.cannotPlay)
  }
}

/// A Mac that answers nothing about its episodes.
private struct UnreachableEpisodeHost: LociModel.Host {
  func run<C: Command>(_ command: C) async throws(HostError) -> C.Reply { throw .offline }
  func subscribe<S: Subscription>(_ subscription: S) -> AsyncStream<Feed<S.Value>> { AsyncStream { $0.finish() } }
  func upload(_ file: LocalFile) async throws(HostError) -> Upload { throw .offline }
  func localFile(_ place: LocalPlace) async -> LocalFile? { nil }
  func modelSettingsAccess() async -> (any ModelSettingsAccess)? { nil }
}
