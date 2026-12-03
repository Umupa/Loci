import LociClient
import LociMobileUI
import LociModel
import SwiftUI
import UIKit

/// The paired Mac's interface, rebuilt with each change of its link, or the pairing screen that finds the first
/// Mac nearby or scans its code; a Mac just paired by its code waits until the pairing screen has shown it. With more than one paired Mac, the first one paired is shown. While a Mac is shown, its
/// widgets and live activities are kept up with it, and the links shared to Loci go to it.
struct PhoneRoot: View {
  let paired: PairedMacs
  let folder: MachineFolder
  @Environment(\.scenePhase) private var scenePhase
  @State private var macs: [PairedMachine]?
  @State private var keeper: GlanceKeeper?
  @State private var shares: WaitingShares?
  @State private var greeting = false

  var body: some View {
    Color.clear
      .overlay {
        if let macs {
          if let mac = macs.first, !greeting {
            MobileRoot(
              host: paired.open(mac.machine.id), mac: mac, machines: paired,
              panelOrder: folder.panelOrder(on: mac.machine.id), offline: folder.offline(on: mac.machine.id)
            )
            .waitingLinks(shares?.links ?? .none)
            .id(mac.machine.id)
            .task(id: mac.machine.id) { await keep(mac) }
            .task(id: mac.link) {
              await keeper?.reached(mac)
              await shares?.send(mac)
            }
          } else {
            PairingScreen(
              machines: paired, camera: .onThisPhone, clipboard: { UIPasteboard.general.string }, holding: $greeting)
          }
        }
      }
      .task {
        await paired.start()
        for await macs in paired.macs() { self.macs = macs }
      }
      .task(id: scenePhase) {
        await keeper?.activeChanged(scenePhase == .active)
        if scenePhase == .active, let shares { await shares.send(shares.mac) }
      }
  }

  private func keep(_ mac: PairedMachine) async {
    let keeper = GlanceKeeper(folder: folder, host: paired.open(mac.machine.id), mac: mac)
    self.keeper = keeper
    let shares = WaitingShares(folder: folder, host: paired.open(mac.machine.id), mac: mac)
    self.shares = shares
    await shares.send(mac)
    await keeper.run()
  }
}
