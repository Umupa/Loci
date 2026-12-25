import Foundation
import LociClient
import LociModel
import LociRemote
import LociStore

extension MachinesService {
  /// The service on this Mac's network with a built-in default relay.
  public static func onThisMac(
    relay address: URL, registrationKey: String, local: any LociModel.Host, support: URL, secrets: Secrets
  ) -> MachinesService? {
    onThisMac(
      optionalRelay: address, registrationKey: registrationKey, local: local, support: support, secrets: secrets)
  }

  /// The service on this Mac's network even when no built-in relay was baked into `Info.plist`, so local-network
  /// pairing works out of the box and configuring a self-hosted relay in Settings goes live without restarting.
  public static func onThisMac(
    optionalRelay address: URL?, registrationKey: String?, local: any LociModel.Host, support: URL, secrets: Secrets
  ) -> MachinesService? {
    let key: DeviceKey
    do {
      key = try deviceKey(in: secrets.folder)
    } catch {
      log.error("no device key: \(String(describing: error), privacy: .public)")
      return nil
    }
    let builtIn: Relay?
    if let address, address.scheme != nil, let registrationKey, !registrationKey.isEmpty {
      builtIn = Relay(address: address, registrationKey: registrationKey)
    } else {
      builtIn = nil
    }
    return MachinesService(
      this: Machine(id: key.machineID, name: ThisMac.name, model: ThisMac.model), key: key, local: local,
      access: RelayAccess(
        optionalRelay: builtIn, dialer: NetworkDialer(), dataIdle: .seconds(300)),
      folder: MachineFolder(root: support), phones: PairedPhones(root: support), discovery: BonjourDiscovery(),
      changes: PathChanges(), addresses: InterfaceAddresses(), sleepGuard: PowerAssertion(),
      now: { Timestamp(.now) }, newID: { EntityID() }, relayCoordinator: .system)
  }

  static func deviceKey(in vault: any KeyVault) throws -> DeviceKey {
    if let stored = try vault.load() { return try DeviceKey(rawRepresentation: stored) }
    let key = try DeviceKey()
    try vault.save(key.rawRepresentation)
    return key
  }
}
