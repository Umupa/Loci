import SwiftUI

/// Whether the phone's camera can scan for the pairing screen.
public enum CameraAccess: Hashable, Sendable {
  case ready
  /// The person has not been asked yet; the screen asks when it appears.
  case notAsked
  case denied
  /// No camera that can scan here: a simulator, or a device whose camera is restricted.
  case unavailable
}

/// The camera as the app hands it to `PairingScreen`: the live picture and how to ask for it. The picture
/// calls `found` with the text of every QR code it sees.
public struct Camera<Viewfinder: View> {
  let access: CameraAccess
  let request: @MainActor () async -> CameraAccess
  let openSettings: @MainActor () -> Void
  let viewfinder: @MainActor (_ found: @escaping @MainActor (String) -> Void) -> Viewfinder

  public init(
    access: CameraAccess, request: @escaping @MainActor () async -> CameraAccess,
    openSettings: @escaping @MainActor () -> Void,
    viewfinder: @escaping @MainActor (_ found: @escaping @MainActor (String) -> Void) -> Viewfinder
  ) {
    self.access = access
    self.request = request
    self.openSettings = openSettings
    self.viewfinder = viewfinder
  }
}
