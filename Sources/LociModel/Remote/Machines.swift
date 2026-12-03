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
}

extension Machines {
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
