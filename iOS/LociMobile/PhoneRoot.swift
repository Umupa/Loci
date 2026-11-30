import LociClient
import LociMobileUI
import LociModel
import SwiftUI
import UIKit

/// The paired Mac's interface, rebuilt with each change of its link, or the pairing screen that scans the
/// first Mac's code. With more than one paired Mac, the first one paired is shown.
struct PhoneRoot: View {
  let paired: PairedMacs
  let folder: MachineFolder
  @State private var macs: [PairedMachine]?

  var body: some View {
    Color.clear
      .overlay {
        if let macs {
          if let mac = macs.first {
            MobileRoot(
              host: paired.open(mac.machine.id), mac: mac.machine, link: mac.link,
              panelOrder: folder.panelOrder(on: mac.machine.id))
              .id(mac.machine.id)
          } else {
            PairingScreen(machines: paired, camera: .onThisPhone, clipboard: { UIPasteboard.general.string })
          }
        }
      }
      .task {
        await paired.start()
        for await macs in paired.macs() { self.macs = macs }
      }
  }
}
