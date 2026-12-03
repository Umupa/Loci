import Foundation
import LociModel
import Network

/// A Mac seen on the local network just now, and where to dial it while it is there. Where it is is never kept:
/// it is found again each time.
public struct Sighting: Equatable, Sendable {
  public let mac: NearbyMac
  /// Whether its Loci takes direct connections; one from before them is only listed.
  public let acceptsDirect: Bool
  let endpoint: Endpoint

  enum Endpoint: Equatable, Sendable {
    case bonjour(Bonjour.Endpoint)
    /// A Mac on a `LoopbackLAN`, by its place there.
    case loopback(Int)
  }

  public var id: MachineID { mac.id }
  public var publicKey: Data { mac.address.publicKey }
}
