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

/// What the phone may change about the Mac it shows: how to reach it, and forgetting it.
struct MacControl {
  let setReach: (Reach) -> Void
  let remove: () -> Void
}

extension EnvironmentValues {
  @Entry var mac: MacState?
  @Entry var macControl: MacControl?
  /// What the person calls the companion.
  @Entry var companionName = "Loci"
}
