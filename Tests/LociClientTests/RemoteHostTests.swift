import Foundation
import LociClient
import LociModel
import LociRemote
import Testing

/// A paired Mac that is not on the relay: what was seen of it is still readable, nothing can be changed.
@Suite(.timeLimit(.minutes(1)))
struct RemoteHostTests {
  static func withOfflineMac(_ body: (any LociModel.Host, MachineFolder, MachineID) async throws -> Void) async throws {
    try await Client.withFolder { folder in
      let relay = LoopbackRelay()
      let key = try DeviceKey()
      let studio = Machine(id: key.machineID, name: "Mac Studio", model: .studio)
      try folder.saveRoster([
        PairedPeer(machine: studio, address: key.address, pairedAt: Timestamp(millisecondsSince1970: 0))
      ])
      let phone = try Client(on: relay, folder: folder)
      await phone.paired.start()
      try await body(phone.paired.open(studio.id), folder, studio.id)
      await phone.paired.stop()
    }
  }

  @Test func whatWasSeenIsReadWhileTheMacIsOffline() async throws {
    try await Self.withOfflineMac { host, folder, studio in
      try folder.cache(
        Data("[]".utf8), as: ListItems.name, request: WireCodec.encode(ListItems()), on: studio)

      #expect(try await host.run(ListItems()).isEmpty)
    }
  }

  @Test func anEpisodeKeptOnThisDevicePlaysFromHereEvenWithTheMacOffline() async throws {
    try await Self.withOfflineMac { host, folder, studio in
      let episode = EntityID()
      #expect(await host.localFile(.media(episode)) == nil)
      try await folder.offline(on: studio)
        .keepMedia(
          episode, fileExtension: "m4a",
          pieces: AsyncThrowingStream {
            $0.yield(Data("ab".utf8))
            $0.finish()
          })

      #expect(await host.localFile(.media(episode))?.url.pathExtension == "m4a")
      #expect(await host.localFile(.item(episode)) == nil)
    }
  }

  /// IP-S95: a site's address runs out in hours and the Mac's file needs the Mac, so an episode is never played
  /// from what was last heard about it.
  @Test func whereAnEpisodePlaysFromIsNotReadFromWhatWasKept() async throws {
    try await Self.withOfflineMac { host, folder, studio in
      let episode = EntityID()
      let stale = Playback.online(OnlineStream(url: URL(string: "https://e.com/e.mp3")!, audioOnly: true))
      try folder.cache(
        WireCodec.replyBody(stale), as: ReadPlayback.name, request: WireCodec.encode(ReadPlayback(item: episode)),
        on: studio)

      await #expect(throws: HostError.offline) { _ = try await host.run(ReadPlayback(item: episode)) }
    }
  }

  @Test func nothingSeenAndNothingChangedWhileTheMacIsOffline() async throws {
    try await Self.withOfflineMac { host, _, _ in
      await #expect(throws: HostError.offline) { _ = try await host.run(ListItems()) }
      await #expect(throws: HostError.offline) {
        _ = try await host.run(AddTextItem(fileName: "cfs.md", text: "# CFS"))
      }
    }
  }

  @Test func whatOnlyTheCompanionsMacCanDoIsRefusedAtOnce() async throws {
    try await Self.withOfflineMac { host, _, _ in
      await #expect(
        throws: HostError.invalidRequest("\(Connect.name) can only be done on the Mac the companion lives on")
      ) {
        _ = try await host.run(Connect(ConnectorID("notion")))
      }
    }
  }

  @Test func aMacNotInTheRosterIsOffline() async throws {
    try await Client.withFolder { folder in
      let phone = try Client(on: LoopbackRelay(), folder: folder)
      let host = phone.paired.open(MachineID(publicKey: Data(repeating: 3, count: 32)))

      await #expect(throws: HostError.offline) { _ = try await host.run(ListItems()) }
    }
  }
}
