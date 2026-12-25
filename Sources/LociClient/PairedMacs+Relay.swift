import Foundation
import LociModel
import LociRemote

extension PairedMacs {
  public func relayURL(for machine: MachineID) async -> URL? {
    peers.first { $0.machine.id == machine }?.relayURL
  }

  @discardableResult
  public func setRelayURL(_ url: String?, for machine: MachineID) async throws(HostError) -> URL? {
    let parsed = try RelaySettings.parseURL(url)
    guard let index = peers.firstIndex(where: { $0.machine.id == machine }) else {
      throw .notFound(machine.fingerprint)
    }
    guard peers[index].relayURL != parsed else { return parsed }
    peers[index].relayURL = parsed
    save()
    await links[machine]?.updatePeerRelayURL(parsed)
    return parsed
  }

  public func clientRelayURL() async -> URL? {
    clientCustomRelay
  }

  @discardableResult
  public func setClientRelayURL(_ url: String?) async throws(HostError) -> URL? {
    let parsed = try RelaySettings.parseURL(url)
    guard clientCustomRelay != parsed else { return parsed }
    clientCustomRelay = parsed
    do {
      try folder.saveClientRelayURL(parsed)
    } catch {
      throw .storage(error.localizedDescription)
    }
    for link in links.values {
      await link.updateClientRelayURL(parsed)
    }
    return parsed
  }

  /// Updates or clears (`nil`) the default relay used for Macs without a per-peer override, reconnecting active
  /// default-relay links.
  package func setDefaultRelay(_ relay: Relay?) async {
    if let relay {
      access.relay = relay
      access.hasDefaultRelay = true
    } else {
      access.hasDefaultRelay = false
    }
    for link in links.values {
      await link.updateDefaultRelay(relay)
    }
  }
}
