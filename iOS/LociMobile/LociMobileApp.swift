import LociClient
import LociModel
import SwiftUI
import UIKit

@main
struct LociMobileApp: App {
  @State private var access = Access.onThisPhone()

  var body: some Scene {
    WindowGroup {
      switch access {
      case .ready(let paired): PhoneRoot(paired: paired)
      case .missing(let availability): MissingRelayView(availability: availability)
      }
    }
  }
}

/// What the phone can reach: its paired Macs, or why it cannot reach any.
enum Access {
  case ready(PairedMacs)
  case missing(RemoteAvailability)

  /// The relay's address is written into the app's Info.plist when it is built.
  @MainActor static func onThisPhone() -> Access {
    guard let address = (Bundle.main.object(forInfoDictionaryKey: "LociRelayURL") as? String).flatMap(URL.init),
      address.scheme != nil
    else { return .missing(.missingRelay) }
    let folder = MachineFolder(root: URL.applicationSupportDirectory.appending(path: "Loci"))
    guard let paired = PairedMacs.onThisPhone(named: UIDevice.current.name, relay: address, folder: folder)
    else { return .missing(.unavailable) }
    return .ready(paired)
  }
}
