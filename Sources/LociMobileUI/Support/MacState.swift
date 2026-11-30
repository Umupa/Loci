import LociModel
import SwiftUI

/// The Mac the phone shows and how it can be reached now.
struct MacState: Equatable {
  let machine: Machine
  let link: LociModel.Link

  /// Whether nothing can be changed now: the Mac is offline or being dialed again. What was kept stays readable.
  var isOffline: Bool { link != .connected }
}

extension EnvironmentValues {
  @Entry var mac: MacState?
  /// What the person calls the companion.
  @Entry var companionName = "Loci"
}
