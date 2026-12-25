import LociModel
import SwiftUI

/// The Mac the phone shows, how it can be reached now, and how the phone may reach it.
struct MacState: Equatable {
  let machine: Machine
  let link: LociModel.Link
  var reach = Reach.automatic

  /// Whether nothing can be changed now: the Mac is offline or being dialed again. What was kept stays readable.
  var isOffline: Bool { !link.isConnected }
  /// Whether the Mac may only be reached on this network, and the phone is not on it.
  var away: Bool { link == .away }
}

/// What the phone may change about the Macs it is paired with: how to reach one, forgetting one, which one it
/// shows, and pairing another.
struct MacControl {
  let setReach: (Reach, MachineID) -> Void
  let remove: (MachineID) -> Void
  let choose: (MachineID) -> Void
  let pairAnother: () -> Void
  var relayURL: (MachineID) async -> URL? = { _ in nil }
  var setRelayURL: (String?, MachineID) async throws(HostError) -> URL? = { _, _ in nil }

  /// Changes nothing, for a gallery of the screens.
  static var none: MacControl {
    MacControl(setReach: { _, _ in }, remove: { _ in }, choose: { _ in }, pairAnother: {})
  }
}

extension EnvironmentValues {
  @Entry var mac: MacState?
  /// Every paired Mac, the one shown among them, in the order they were paired.
  @Entry var pairedMacs: [MacState] = []
  @Entry var macControl: MacControl?
}
