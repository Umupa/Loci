import Foundation
import LociModel
import LociRemote

extension PairedMacs {
  /// This phone as a client of its paired Macs, straight to them on the same network and through each Mac's
  /// self-hosted relay or `address` otherwise, with the data lane pre-warmed for instant media streaming.
  public static func onThisPhone(named name: String, relay address: URL, folder: MachineFolder) -> PairedMacs? {
    onThisPhone(named: name, optionalRelay: address, folder: folder)
  }

  /// This phone as a client of its paired Macs even when no built-in relay URL was baked into `Info.plist`,
  /// allowing LAN pairing and automatic self-hosted relay discovery from a Mac's QR code or invite link.
  public static func onThisPhone(named name: String, optionalRelay address: URL?, folder: MachineFolder) -> PairedMacs?
  {
    let key: DeviceKey
    do {
      key = try folder.deviceKey()
    } catch {
      log.error("no device key: \(String(describing: error), privacy: .public)")
      return nil
    }
    let defaultRelay = address.map { Relay(address: $0, registrationKey: nil) }
    return PairedMacs(
      as: .phone(Phone(id: PhoneID(publicKey: key.publicKey), name: name)), key: key,
      access: RelayAccess(
        optionalRelay: defaultRelay, dialer: NetworkDialer(), dataIdle: .seconds(300), prewarmData: true),
      direct: DirectAccess(discovery: BonjourDiscovery(), changes: PathChanges()), folder: folder,
      now: { Timestamp(.now) })
  }
}
