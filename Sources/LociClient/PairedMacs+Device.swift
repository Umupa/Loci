import Foundation
import LociModel
import LociRemote

extension PairedMacs {
  /// This phone as a client of its paired Macs, straight to them on the same network and through the relay at
  /// `address` otherwise, with its key kept in `folder` (made the first time). Only a Mac registers with the relay, so no registration key is needed.
  /// `nil` when the key cannot be read or kept, which leaves the phone without its Macs rather than with a
  /// key that changes on every launch.
  public static func onThisPhone(named name: String, relay address: URL, folder: MachineFolder) -> PairedMacs? {
    let key: DeviceKey
    do {
      key = try folder.deviceKey()
    } catch {
      log.error("no device key: \(String(describing: error), privacy: .public)")
      return nil
    }
    return PairedMacs(
      as: .phone(Phone(id: PhoneID(publicKey: key.publicKey), name: name)), key: key,
      access: RelayAccess(relay: Relay(address: address, registrationKey: nil), dialer: NetworkDialer()),
      direct: DirectAccess(discovery: BonjourDiscovery(), changes: PathChanges()), folder: folder,
      now: { Timestamp(.now) })
  }
}
