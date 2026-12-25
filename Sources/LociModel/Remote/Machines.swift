import Foundation

/// The Macs a device is paired with, and the host behind each. All an iPhone knows about the network.
public protocol PairedMachines: Sendable {
  /// The paired Macs now, in the order they were paired, then again whenever one is paired or removed or its
  /// link changes.
  func macs() -> AsyncStream<[PairedMachine]>
  /// The host behind a Mac's data; the same id always gives the same host. A Mac that is not in the roster
  /// gives a host whose commands fail with `HostError.offline`.
  func open(_ machine: MachineID) -> any Host
  /// Pairs with the Mac that made the link.
  func accept(_ invite: Invite) async throws(PairingFailure) -> Machine
  /// Forgets the Mac at once, closes its connections, and tells it if it can be reached.
  func remove(_ machine: MachineID) async
  /// The Macs on the same network running Loci and not paired yet, for as long as the stream is held.
  func nearby() -> AsyncStream<[NearbyMac]>
  /// Asks a nearby Mac to pair, by a code shown on both, over a direct connection. Dropping the stream cancels
  /// the pairing on both ends.
  func pair(with mac: NearbyMac) -> AsyncStream<PairingStep>
  /// Keeps the ways a paired Mac may be reached, and chooses the way its connection goes again.
  func setReach(_ reach: Reach, for machine: MachineID) async
  /// Custom self-hosted relay URL learned or configured for reaching `machine`; `nil` when using the default relay.
  func relayURL(for machine: MachineID) async -> URL?
  /// Sets or clears (`nil` / empty) the custom relay URL for reaching `machine`, reconnecting its link.
  @discardableResult
  func setRelayURL(_ url: String?, for machine: MachineID) async throws(HostError) -> URL?
  /// Client-wide custom fallback relay URL; `nil` when using the built-in relay.
  func clientRelayURL() async -> URL?
  /// Sets or clears (`nil` / empty) the client-wide custom fallback relay URL, reconnecting links that use it.
  @discardableResult
  func setClientRelayURL(_ url: String?) async throws(HostError) -> URL?
}

extension PairedMachines {
  public func relayURL(for machine: MachineID) async -> URL? { nil }

  @discardableResult
  public func setRelayURL(_ url: String?, for machine: MachineID) async throws(HostError) -> URL? {
    try RelaySettings.parseURL(url)
  }

  public func clientRelayURL() async -> URL? { nil }

  @discardableResult
  public func setClientRelayURL(_ url: String?) async throws(HostError) -> URL? {
    try RelaySettings.parseURL(url)
  }
}

/// The Macs the window can show, and pairing new ones. The interface knows nothing else about the network.
public protocol Machines: PairedMachines {
  /// Whether this Mac can reach the relay and pair with other Macs.
  var availability: RemoteAvailability { get }
  /// This Mac, the paired Macs and the paired phones now, then again whenever any of them changes.
  func roster() -> AsyncStream<Roster>
  /// The requests waiting for an answer, again whenever one arrives, is answered, or is withdrawn.
  func requests() -> AsyncStream<[PairingRequest]>
  func answer(_ request: PairingRequest.ID, allow: Bool) async
  /// A new link for another Mac to paste. It works once, until it expires.
  func invite() async throws(PairingFailure) -> Invite
  /// Forgets the phone at once, closes its connections, and tells it if it is connected.
  func remove(_ phone: PhoneID) async
  /// This Mac's self-hosted relay settings.
  func relaySettings() async -> RelaySettings
  /// Updates this Mac's self-hosted relay settings and hot-reconnects its relay registration and paired Macs.
  @discardableResult
  func setRelaySettings(_ settings: SetRelaySettings) async throws(HostError) -> RelaySettings
}

extension Machines {
  public func relaySettings() async -> RelaySettings { RelaySettings() }

  @discardableResult
  public func setRelaySettings(_ settings: SetRelaySettings) async throws(HostError) -> RelaySettings {
    let url = try RelaySettings.parseURL(settings.url)
    let hasKey: Bool
    switch settings.registrationKey {
    case .keep: hasKey = false
    case .set(let key): hasKey = !(key?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
    }
    return RelaySettings(url: url, hasRegistrationKey: url != nil && hasKey)
  }
  public func macs() -> AsyncStream<[PairedMachine]> {
    let rosters = roster()
    let (macs, continuation) = AsyncStream.makeStream(
      of: [PairedMachine].self, bufferingPolicy: .bufferingNewest(1))
    let forwarding = Task {
      for await roster in rosters { continuation.yield(roster.paired) }
      continuation.finish()
    }
    continuation.onTermination = { _ in forwarding.cancel() }
    return macs
  }
}
