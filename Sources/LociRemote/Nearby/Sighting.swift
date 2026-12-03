import Foundation
import LociModel
import Network

/// A Mac seen on the local network just now, or one of the addresses it gave, and where to dial it. A Mac seen
/// nearby is found again each time; its addresses are kept by whoever it gave them to.
public struct Sighting: Equatable, Sendable {
  public let mac: NearbyMac
  /// Whether its Loci takes direct connections; one from before them is only listed.
  public let acceptsDirect: Bool
  let endpoint: Endpoint

  enum Endpoint: Equatable, Sendable {
    case bonjour(Bonjour.Endpoint)
    /// A Mac on a `LoopbackLAN`, by its place there.
    case loopback(Int)
    case address(DirectAddress)
  }

  /// The Mac at one of the direct addresses it gave.
  package init(_ mac: NearbyMac, at address: DirectAddress) {
    self.mac = mac
    acceptsDirect = true
    endpoint = .address(address)
  }

  init(mac: NearbyMac, acceptsDirect: Bool, endpoint: Endpoint) {
    self.mac = mac
    self.acceptsDirect = acceptsDirect
    self.endpoint = endpoint
  }

  public var id: MachineID { mac.id }
  public var publicKey: Data { mac.address.publicKey }

  /// The way a connection made to it goes: a Mac seen nearby is on this network.
  public var route: Route {
    guard case .address(let address) = endpoint else { return .direct }
    return address.route
  }
}
