import Foundation
import LociModel
import LociRemote
import Synchronization
import Testing

/// Only genuine local-network interfaces are advertised; Tailscale `utun` and `100.64.0.0/10` CGNAT tunnel
/// addresses are excluded so remote sessions use local Wi-Fi/Ethernet or the high-speed relay.
@Suite(.timeLimit(.minutes(1)))
struct InterfaceAddressesTests {
  static let home: [InterfaceAddresses.Interface] = [
    ("lo0", "127.0.0.1"), ("utun4", "100.101.102.103"), ("tailscale0", "100.88.1.2"), ("wg0", "10.8.0.2"),
    ("en0", "192.168.1.20"), ("en0", "169.254.3.4"), ("en1", "17.5.7.9"), ("bridge100", "10.0.0.1"),
  ]

  @Test func localNetworksAreKeptWhileTailscaleTunnelsAndUnreachableAddressesAreExcluded() {
    #expect(
      InterfaceAddresses.addresses(in: Self.home) == [
        LocalAddress(host: "192.168.1.20", kind: .lan),
        LocalAddress(host: "10.0.0.1", kind: .lan),
      ])
  }

  @Test func tailscaleAndTunnelInterfacesAreExcludedEverywhere() {
    #expect(InterfaceAddresses.kind(of: ("en5", "100.64.0.7")) == nil)
    #expect(InterfaceAddresses.kind(of: ("en0", "100.127.255.254")) == nil)
    #expect(InterfaceAddresses.kind(of: ("utun2", "10.8.0.2")) == nil)
    #expect(InterfaceAddresses.kind(of: ("utun4", "192.168.1.50")) == nil)
    #expect(InterfaceAddresses.kind(of: ("tailscale0", "100.90.1.1")) == nil)
    #expect(InterfaceAddresses.kind(of: ("en0", "172.20.1.1")) == .lan)
    #expect(InterfaceAddresses.kind(of: ("en0", "100.128.0.1")) == nil)
  }

  @Test func recognizesTailscaleMagicDNSAndCGNATHosts() {
    #expect(InterfaceAddresses.isTailscaleOrCGNAT("100.64.0.1"))
    #expect(InterfaceAddresses.isTailscaleOrCGNAT("100.101.102.103"))
    #expect(InterfaceAddresses.isTailscaleOrCGNAT("100.127.255.254"))
    #expect(InterfaceAddresses.isTailscaleOrCGNAT("studio.tail1234.ts.net"))
    #expect(InterfaceAddresses.isTailscaleOrCGNAT("STUDIO.TAIL1234.TS.NET."))
    #expect(InterfaceAddresses.isTailscaleOrCGNAT("mac.tailscale.net"))
    #expect(!InterfaceAddresses.isTailscaleOrCGNAT("192.168.1.20"))
    #expect(!InterfaceAddresses.isTailscaleOrCGNAT("10.0.0.5"))
    #expect(!InterfaceAddresses.isTailscaleOrCGNAT("100.63.255.255"))
    #expect(!InterfaceAddresses.isTailscaleOrCGNAT("100.128.0.1"))
  }

  @Test func theAddressesGoOutAgainOnlyWhenTheyChange() async throws {
    let current = Mutex<[InterfaceAddresses.Interface]>([("en0", "192.168.1.20"), ("utun4", "100.101.102.103")])
    let network = NetworkSwitch()
    let addresses = InterfaceAddresses(interfaces: { current.withLock { $0 } }, changes: network)
    var lists = addresses.watch().makeAsyncIterator()
    #expect(await lists.next() == [LocalAddress(host: "192.168.1.20", kind: .lan)])

    await network.change()
    current.withLock { $0 = [("en0", "192.168.7.4"), ("utun4", "100.99.88.77")] }
    await network.change()

    #expect(await lists.next() == [LocalAddress(host: "192.168.7.4", kind: .lan)])
  }
}
