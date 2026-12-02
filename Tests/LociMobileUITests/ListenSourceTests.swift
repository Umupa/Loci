import Foundation
import LociModel
import LociReaderKit
import Testing

@testable import LociMobileUI

@MainActor
struct ListenSourceTests {
  static let stream = OnlineStream(url: URL(string: "https://e.com/e112.mp3")!, audioOnly: true)

  @Test func aCopyOnThisDevicePlaysEvenWithTheMacOffline() async throws {
    let file = LocalFile(URL(filePath: "/tmp/e112.m4a"))
    let source = await ListenSource.choose(for: EntityID(), on: EpisodeHost(kept: file, playback: nil))
    guard case .file(let chosen) = source else {
      Issue.record("expected the device's copy, got \(String(describing: source))")
      return
    }
    #expect(chosen == file)
  }

  @Test func otherwiseTheMacsFileIsReadInRangesAndTheSiteIsTheLastResort() async throws {
    let fromMac = await ListenSource.choose(for: EntityID(), on: EpisodeHost(kept: nil, playback: .downloaded))
    guard case .ranges = fromMac else {
      Issue.record("expected ranges, got \(String(describing: fromMac))")
      return
    }
    let fromSite = await ListenSource.choose(
      for: EntityID(), on: EpisodeHost(kept: nil, playback: .online(Self.stream)))
    guard case .online(let stream) = fromSite else {
      Issue.record("expected the site, got \(String(describing: fromSite))")
      return
    }
    #expect(stream == Self.stream)
    #expect(await ListenSource.choose(for: EntityID(), on: EpisodeHost(kept: nil, playback: nil)) == nil)
  }
}

/// A Mac with one episode: maybe kept on this device, maybe downloaded on the Mac or only on the site.
private struct EpisodeHost: LociModel.Host {
  let kept: LocalFile?
  let playback: Playback?

  func run<C: Command>(_ command: C) async throws(HostError) -> C.Reply {
    let reply: Any? =
      switch command {
      case is ReadPlayback: playback
      case is ReadMediaFileInfo: MediaFileInfo(byteCount: 1000, fileExtension: "m4a")
      default: nil
      }
    guard let typed = reply as? C.Reply else { throw .offline }
    return typed
  }

  func subscribe<S: Subscription>(_ subscription: S) -> AsyncStream<Feed<S.Value>> { AsyncStream { $0.finish() } }
  func upload(_ file: LocalFile) async throws(HostError) -> Upload { throw .offline }
  func localFile(_ place: LocalPlace) async -> LocalFile? { kept }
  func modelSettingsAccess() async -> (any ModelSettingsAccess)? { nil }
}

@MainActor
struct ListeningFailureTests {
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
