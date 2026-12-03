import Foundation
import LociClient
import LociModel
import LociRemote
import Testing

/// R-S15: what the Mac said it understands decides what is asked of it.
@Suite(.timeLimit(.minutes(1)))
struct CapabilityTests {
  static let withoutListing = WireCapabilities(
    protocolVersion: Wire.protocolVersion,
    commands: Wire.capabilities.commands.subtracting([ListItems.name]),
    subscriptions: Wire.capabilities.subscriptions.subtracting([AllItems.name]))

  /// A phone paired with a Mac that answers with `capabilities`, connected.
  static func connected(
    to capabilities: WireCapabilities?, _ body: (any LociModel.Host, FakeMac) async throws -> Void
  ) async throws {
    try await Client.withFolder { folder in
      let relay = LoopbackRelay()
      let studio = try await FakeMac("Mac Studio", on: relay, answer: .welcome, capabilities: capabilities)
      try folder.saveRoster([studio.peer])
      let phone = try Client(on: relay, folder: folder)
      await phone.paired.start()
      var macs = phone.paired.macs().makeAsyncIterator()
      while let now = await macs.next(), now.first?.link.isConnected != true {}
      try await body(phone.paired.open(studio.machine.id), studio)
      await phone.paired.stop()
    }
  }

  @Test func aCommandTheMacDoesNotKnowIsOlderMacWithoutBeingSent() async throws {
    try await Self.connected(to: Self.withoutListing) { host, studio in
      await #expect(throws: HostError.olderMac) { _ = try await host.run(ListItems()) }
      await #expect(throws: FakeMac.served) { _ = try await host.run(AddTextItem(fileName: "cfs.md", text: "# CFS")) }

      #expect(studio.requests == [AddTextItem.name])
    }
  }

  @Test func aSubscriptionTheMacDoesNotKnowIsOlderMacWithoutBeingSent() async throws {
    try await Self.connected(to: Self.withoutListing) { host, studio in
      var feeds = host.subscribe(AllItems()).makeAsyncIterator()

      #expect(await feeds.next() == .unavailable(.olderMac))
      #expect(studio.requests.isEmpty)
    }
  }

  @Test func aMacFromBeforeTheExchangeIsAskedEverything() async throws {
    try await Self.connected(to: nil) { host, studio in
      await #expect(throws: FakeMac.served) { _ = try await host.run(ListItems()) }

      #expect(studio.requests == [ListItems.name])
    }
  }
}
