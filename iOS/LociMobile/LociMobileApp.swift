import LociClient
import LociMobileUI
import LociModel
import SwiftUI
import UIKit

@main
struct LociMobileApp: App {
  @Environment(\.scenePhase) private var scenePhase
  @UIApplicationDelegateAdaptor(PhoneAppDelegate.self) private var delegate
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

  /// The relay's address is written into the app's Info.plist when it is built. The folder is the one shared with
  /// the widgets; a build without the App Group keeps it to itself, and its widgets stay empty.
  @MainActor static func onThisPhone() -> Access {
    guard let address = (Bundle.main.object(forInfoDictionaryKey: "LociRelayURL") as? String).flatMap(URL.init),
      address.scheme != nil
    else { return .missing(.missingRelay) }
    let folder =
      MachineFolder.shared(group: SharedGroup.id)
      ?? MachineFolder(root: URL.applicationSupportDirectory.appending(path: "Loci"))
    guard let paired = PairedMacs.onThisPhone(named: UIDevice.current.name, relay: address, folder: folder)
    else { return .missing(.unavailable) }
    return .ready(paired, folder)
  }
}
