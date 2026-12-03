import Foundation
import LociModel
import Synchronization
import Testing

@testable import LociMobileUI

@MainActor
struct ListeningTests {
  @Test func anEpisodeTheMacCannotHandOverSaysTheMacIsAway() async throws {
    let episode = try Item(id: EntityID(), kind: .audio(duration: .seconds(60)), title: "e")
    let listening = Listening(host: UnreachableEpisodeHost())
    await listening.listen(to: episode)
    #expect(listening.trouble == .macAway)
  }

  /// IP-S94: once the episode has played to its end, nothing is left playing and the ring goes.
  @Test func anEpisodePlayedToItsEndStopsAndIsGone() async throws {
    let file = FileManager.default.temporaryDirectory.appending(path: "episode-\(UUID().uuidString).wav")
    defer { try? FileManager.default.removeItem(at: file) }
    try Data(count: 64).write(to: file)
    let episode = try Item(id: EntityID(), kind: .audio(duration: .seconds(60)), title: "e")
    let listening = Listening(host: KeptEpisodeHost(file: LocalFile(file)))
    await listening.listen(to: episode)
    let player = try #require(listening.player)

    player.ended()

    #expect(listening.item == nil)
    #expect(listening.player == nil)
  }

  @Test func anEpisodeShowsAtOnceWhileWhereItWasLeftIsStillOnTheWay() async throws {
    let episode = try Item(id: EntityID(), kind: .audio(duration: .seconds(60)), title: "e")
    let host = SlowPlaceHost()
    let listening = Listening(host: host)

    let listens = Task { await listening.listen(to: episode) }
    while !host.asked.withLock({ $0 }) { await Task.yield() }

    #expect(listening.item?.id == episode.id)
    #expect(listening.player == nil)
    host.answer.yield()
    await listens.value
    #expect(listening.player != nil)
  }
}

/// A Mac slow to say where an episode was left: it answers when the test says, with nothing it can hand over.
private final class SlowPlaceHost: LociModel.Host {
  let asked = Mutex(false)
  let answered: AsyncStream<Void>
  let answer: AsyncStream<Void>.Continuation

  init() { (answered, answer) = AsyncStream.makeStream() }

  func run<C: Command>(_ command: C) async throws(HostError) -> C.Reply {
    if command is ReadReadingState {
      asked.withLock { $0 = true }
      for await _ in answered { break }
    }
    throw .offline
  }
  func subscribe<S: Subscription>(_ subscription: S) -> AsyncStream<Feed<S.Value>> { AsyncStream { $0.finish() } }
  func upload(_ file: LocalFile) async throws(HostError) -> Upload { throw .offline }
  func upload(_ bytes: Data, named name: String) async throws(HostError) -> Upload { throw .offline }
  func localFile(_ place: LocalPlace) async -> LocalFile? { nil }
  func modelSettingsAccess() async -> (any ModelSettingsAccess)? { nil }
}

/// A Mac that cannot be reached, with the episode kept on this device.
private struct KeptEpisodeHost: LociModel.Host {
  let file: LocalFile

  func run<C: Command>(_ command: C) async throws(HostError) -> C.Reply { throw .offline }
  func subscribe<S: Subscription>(_ subscription: S) -> AsyncStream<Feed<S.Value>> { AsyncStream { $0.finish() } }
  func upload(_ file: LocalFile) async throws(HostError) -> Upload { throw .offline }
  func upload(_ bytes: Data, named name: String) async throws(HostError) -> Upload { throw .offline }
  func localFile(_ place: LocalPlace) async -> LocalFile? { file }
  func modelSettingsAccess() async -> (any ModelSettingsAccess)? { nil }
}

/// A Mac that answers nothing about its episodes.
private struct UnreachableEpisodeHost: LociModel.Host {
  func run<C: Command>(_ command: C) async throws(HostError) -> C.Reply { throw .offline }
  func subscribe<S: Subscription>(_ subscription: S) -> AsyncStream<Feed<S.Value>> { AsyncStream { $0.finish() } }
  func upload(_ file: LocalFile) async throws(HostError) -> Upload { throw .offline }
  func upload(_ bytes: Data, named name: String) async throws(HostError) -> Upload { throw .offline }
  func localFile(_ place: LocalPlace) async -> LocalFile? { nil }
  func modelSettingsAccess() async -> (any ModelSettingsAccess)? { nil }
}
