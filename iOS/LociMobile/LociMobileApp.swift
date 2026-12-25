import LociClient
import LociMobileUI
import LociModel
import SwiftUI
import UIKit

@main
struct LociMobileApp: App {
  @Environment(\.scenePhase) private var scenePhase
  @State private var access = Access.onThisPhone()

  var body: some Scene {
    WindowGroup {
      switch access {
      case .ready(let paired, let folder):
        PhoneRoot(paired: paired, folder: folder)
          .task(id: scenePhase) {
            if scenePhase == .active { await paired.resume() }
          }
      case .missing(let availability): MissingRelayView(availability: availability)
      }
    }
    .commands { MobileCommands() }
  }
}

/// What the phone can reach: its paired Macs, or why it cannot reach any.
enum Access {
  case ready(PairedMacs, MachineFolder)
  case missing(RemoteAvailability)

  /// Uses the built-in relay from `Info.plist` when present, while still booting without one so the phone can pair
  /// over the local network or automatically learn a self-hosted relay URL from a Mac's QR code or invite link.
  @MainActor static func onThisPhone() -> Access {
    let address = (Bundle.main.object(forInfoDictionaryKey: "LociRelayURL") as? String)
      .flatMap(URL.init)
      .flatMap { $0.scheme != nil ? $0 : nil }
    let folder =
      MachineFolder.shared(in: .main)
      ?? MachineFolder(root: URL.applicationSupportDirectory.appending(path: "Loci"))
    guard let paired = PairedMacs.onThisPhone(named: UIDevice.current.name, optionalRelay: address, folder: folder)
    else { return .missing(.unavailable) }
    return .ready(paired, folder)
  }
}
