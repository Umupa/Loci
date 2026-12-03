import Foundation
import LociClient
import LociModel
import LociRemote
import Testing

@testable import LociHost

/// LD-S5, LD-S10, LD-S12 on the Mac's side: the Mac gives its addresses on every connection, again when they
/// change, and shows a phone that came through a tunnel on a tunnel route.
@Suite(.timeLimit(.minutes(1)))
struct TunnelScenarioTests {
  static func withPairedPhone(_ body: (TwoMacs, DirectScenarioTests.LANPhone) async throws -> Void) async throws {
    try await TwoMacs.with(setting: TwoMacs.Setting(sameNetwork: true, givesAddresses: true)) { macs in
      let phone = try await DirectScenarioTests.LANPhone(macs)
      do {
        _ = try await phone.pair(with: macs, allow: true)
        try await body(macs, phone)
      } catch {
        await phone.stop()
        throw error
      }
      await phone.stop()
    }
  }

  @Test func theMacGivesItsAddressesWithThePortItListensOn() async throws {
    try await Self.withPairedPhone { macs, phone in
      let lan = try #require(await macs.network.address(of: macs.studio.member, .lan))
      let tunnel = try #require(await macs.network.address(of: macs.studio.member, .tunnel))

      #expect(await phone.remembered { $0 == [lan, tunnel] })
    }
  }

  @Test func aPhoneThatLeavesTheNetworkButSharesATunnelIsShownOnATunnelRoute() async throws {
    try await Self.withPairedPhone { macs, phone in
      #expect(await macs.roster(of: macs.studio) { $0.phones.first?.route == .direct } != nil)
      #expect(await phone.remembered { !$0.isEmpty })

      await macs.network.tunnel(phone.member, macs.studio.member)
      await macs.network.leave(phone.member)
      await phone.network.change()
      let clock = macs.setting.clock
      try #require(await until { clock.remainingSleeps.contains(DirectScenarioTests.LANPhone.probe) })
      clock.advance(by: DirectScenarioTests.LANPhone.probe)

      #expect(await macs.roster(of: macs.studio) { $0.phones.first?.route == .tunnel } != nil)
      #expect(await firstOf(phone.paired.macs()) { $0.first?.link == .connected(.tunnel) } != nil)
    }
  }
}

extension DirectScenarioTests.LANPhone {
  /// Whether the addresses the phone keeps for its one Mac come to match.
  func remembered(_ match: @escaping @Sendable ([DirectAddress]) -> Bool) async -> Bool {
    let folder = MachineFolder(root: place.root)
    return await until { folder.roster().first.map { match($0.addresses) } ?? false }
  }
}
