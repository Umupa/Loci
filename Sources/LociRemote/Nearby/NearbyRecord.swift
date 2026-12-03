import Foundation
import LociModel

/// What a Mac tells the local network about itself in its Bonjour TXT record: enough to be listed, recognized
/// by its key, and dialed. The Mac's id is not sent; it is the fingerprint of the key.
enum NearbyRecord {
  static let serviceType = "_loci._tcp"

  static func entries(of mac: NearbyMac) -> [String: String] {
    [
      "n": mac.name, "m": mac.model.rawValue, "t": mac.address.routeToken,
      "k": Base64URL.encode(mac.address.publicKey), "d": "1",
    ]
  }

  static func mac(from entries: [String: String]) -> NearbyMac? {
    guard let name = entries["n"], !name.isEmpty, let token = entries["t"],
      let key = entries["k"].flatMap(Base64URL.decode), let address = PeerAddress(routeToken: token, publicKey: key)
    else { return nil }
    return NearbyMac(name: name, model: entries["m"].flatMap(MachineModel.init(rawValue:)) ?? .other, address: address)
  }

  /// A Loci from before direct connections announces itself without it; its listener only carries the record.
  static func acceptsDirect(_ entries: [String: String]) -> Bool {
    entries["d"] == "1"
  }
}
