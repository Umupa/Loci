import LociClient
import LociMobileUI
import LociModel
import SwiftUI
import UIKit

/// The interface of the Mac shown, rebuilt with each change of its link, or the pairing screen that finds the first
/// Mac nearby or scans its code; a Mac just paired by its code waits until the pairing screen has shown it. With
/// more than one paired Mac, the one chosen last is shown, and pairing another shows that one. While a Mac is
/// shown, its widgets and live activities are kept up with it, and the links shared to Loci go to it.
struct PhoneRoot: View {
  let paired: PairedMacs
  let folder: MachineFolder
  @Environment(\.scenePhase) private var scenePhase
  @State private var shown: ShownMacs?
  @State private var keeper: GlanceKeeper?
  @State private var shares: WaitingShares?
  @State private var greeting = false
  @State private var pairingAnother = false
  @State private var greetingAnother = false
  /// The Macs paired when pairing another began, so the pairing screen closes once a new one has joined.
  @State private var pairedBefore: Set<MachineID> = []

  var body: some View {
    Color.clear
      .overlay {
        if let shown {
          if let mac = shown.current, !greeting {
            MobileRoot(
              host: paired.open(mac.machine.id), mac: mac, macs: shown.macs, machines: paired,
              choose: { id in Task { await paired.choose(id) } }, pairAnother: pairAnother,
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
            pairing(holding: $greeting, close: nil)
          }
        }
      }
      .fullScreenCover(isPresented: $pairingAnother) {
        pairing(holding: $greetingAnother) { pairingAnother = false }
      }
      .onChange(of: greetingAnother) { closeOnceAnotherJoined() }
      .onChange(of: shown) { closeOnceAnotherJoined() }
      .task {
        await paired.start()
        for await shown in paired.shown() { self.shown = shown }
      }
      .task(id: scenePhase) {
        await keeper?.activeChanged(scenePhase == .active)
        if scenePhase == .active, let shares { await shares.send(shares.mac) }
      }
  }

  private func pairAnother() {
    pairedBefore = Set(shown?.macs.map(\.id) ?? [])
    pairingAnother = true
  }

  private func closeOnceAnotherJoined() {
    guard pairingAnother, !greetingAnother, let current = shown?.current, !pairedBefore.contains(current.id) else {
      return
    }
    pairingAnother = false
  }

  private func pairing(holding: Binding<Bool>, close: (() -> Void)?) -> some View {
    PairingScreen(
      machines: paired, camera: .onThisPhone, clipboard: { UIPasteboard.general.string }, holding: holding,
      close: close)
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
