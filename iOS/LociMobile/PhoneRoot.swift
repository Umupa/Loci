import LociClient
import LociMobileUI
import LociModel
import SwiftUI

/// The paired Mac's interface, rebuilt with each change of its link, or the invite link that pairs the first
/// Mac. With more than one paired Mac, the first one paired is shown.
struct PhoneRoot: View {
  let paired: PairedMacs
  @State private var macs: [PairedMachine]?

  var body: some View {
    Color.clear
      .overlay {
        if let macs {
          if let mac = macs.first {
            MobileRoot(host: paired.open(mac.machine.id), mac: mac.machine, link: mac.link)
              .id(mac.machine.id)
          } else {
            InviteForm(paired: paired)
          }
        }
      }
      .task {
        await paired.start()
        for await macs in paired.macs() { self.macs = macs }
      }
  }
}
