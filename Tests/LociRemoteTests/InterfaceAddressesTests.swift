import Foundation
import LociModel
import LociRemote
import Synchronization
import Testing

/// LD-S10, LD-S12 on the Mac's side: which of its addresses a Mac gives, and when it gives them again.
@Suite(.timeLimit(.minutes(1)))
struct InterfaceAddressesTests {
  static let home: [InterfaceAddresses.Interface] = [
    ("lo0", "127.0.0.1"), ("utun4", "100.101.102.103"), ("en0", "192.168.1.20"), ("en0", "169.254.3.4"),
    ("en1", "17.5.7.9"), ("bridge100", "10.0.0.1"),
  ]

  @Test func localNetworksComeBeforeTunnelsAndUnreachableAddressesAreLeftOut() {
    #expect(
      InterfaceAddresses.addresses(in: Self.home) == [
        LocalAddress(host: "192.168.1.20", kind: .lan), LocalAddress(host: "10.0.0.1", kind: .lan),
        LocalAddress(host: "100.101.102.103", kind: .tunnel),
      ])
  }

  @Test func aTailscaleAddressIsATunnelOnWhicheverInterfaceItIs() {
    #expect(InterfaceAddresses.kind(of: ("en5", "100.64.0.7")) == .tunnel)
    #expect(InterfaceAddresses.kind(of: ("utun2", "10.8.0.2")) == .tunnel)
    #expect(InterfaceAddresses.kind(of: ("en0", "172.20.1.1")) == .lan)
    #expect(InterfaceAddresses.kind(of: ("en0", "100.128.0.1")) == nil)
  }

  @Test func theAddressesGoOutAtOnceAndAgainWithTheTunnelsNameWhenItIsFound() async throws {
    let found = AsyncStream.makeStream(of: String?.self)
    let addresses = InterfaceAddresses(
      interfaces: { [("en0", "192.168.1.20"), ("utun4", "100.101.102.103")] }, changes: UnchangingNetwork(),
      lookup: { _ in await found.stream.first { _ in true } ?? nil }, patience: .seconds(30),
      clock: ContinuousClock())
    var lists = addresses.watch().makeAsyncIterator()

    #expect(
      await lists.next() == [
        LocalAddress(host: "192.168.1.20", kind: .lan), LocalAddress(host: "100.101.102.103", kind: .tunnel),
      ])
    found.continuation.yield("studio.tail1234.ts.net")
    #expect(await lists.next()?.last == LocalAddress(host: "studio.tail1234.ts.net", kind: .tunnel))
  }

  @Test func aNameThatIsNotFoundHoldsUpNoChange() async throws {
    let current = Mutex<[InterfaceAddresses.Interface]>([("utun4", "100.101.102.103")])
    let network = NetworkSwitch()
    let addresses = InterfaceAddresses(
      interfaces: { current.withLock { $0 } }, changes: network,
      lookup: { _ in
        try? await Task.sleep(for: .seconds(3600))
        return "late.ts.net"
      }, patience: .seconds(3600), clock: ContinuousClock())
    var lists = addresses.watch().makeAsyncIterator()
    #expect(await lists.next() == [LocalAddress(host: "100.101.102.103", kind: .tunnel)])

    current.withLock { $0 = [("en0", "192.168.1.20"), ("utun4", "100.101.102.103")] }
    await network.change()

    #expect(
      await lists.next() == [
        LocalAddress(host: "192.168.1.20", kind: .lan), LocalAddress(host: "100.101.102.103", kind: .tunnel),
      ])
  }

  @Test func theAddressesGoOutAgainOnlyWhenTheyChange() async throws {
    let current = Mutex<[InterfaceAddresses.Interface]>([("en0", "192.168.1.20")])
    let network = NetworkSwitch()
    let addresses = InterfaceAddresses(
      interfaces: { current.withLock { $0 } }, changes: network, lookup: { _ in nil }, patience: .seconds(1),
      clock: ContinuousClock())
    var lists = addresses.watch().makeAsyncIterator()
    #expect(await lists.next() == [LocalAddress(host: "192.168.1.20", kind: .lan)])

    await network.change()
    current.withLock { $0 = [("en0", "192.168.7.4")] }
    await network.change()

    #expect(await lists.next() == [LocalAddress(host: "192.168.7.4", kind: .lan)])
  }
}
