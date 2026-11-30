import LociClient
import LociMobileUI
import LociModel
import SwiftUI

/// The links shared to Loci that wait for the Mac shown: read from the shared folder, sent when the Mac is
/// reachable, and tried again or let go as the person says.
@MainActor @Observable
final class WaitingShares {
  @ObservationIgnored private let folder: MachineFolder
  @ObservationIgnored private let host: any LociModel.Host
  private(set) var mac: PairedMachine
  private(set) var entries: [SharedLink] = []

  init(folder: MachineFolder, host: any LociModel.Host, mac: PairedMachine) {
    self.folder = folder
    self.host = host
    self.mac = mac
    reload()
  }

  /// What `MobileRoot` shows above the composer.
  var links: WaitingLinks {
    WaitingLinks(
      mac: mac.machine.name,
      entries: entries.map { WaitingLinks.Entry(id: $0.id, url: $0.url, why: $0.why, failure: $0.failure) },
      retry: { [weak self] id in self?.retry(id) }, remove: { [weak self] id in self?.remove(id) })
  }

  /// Sends what waits once the Mac is connected; the share extension may have added links meanwhile, so the
  /// folder is read again either way.
  func send(_ mac: PairedMachine) async {
    self.mac = mac
    reload()
    guard mac.link == .connected else { return }
    await ShareSender.send(from: folder, on: mac.machine.id, to: host)
    reload()
  }

  private func retry(_ id: EntityID) {
    try? folder.retry(id)
    reload()
    Task { await send(mac) }
  }

  private func remove(_ id: EntityID) {
    try? folder.remove(id)
    reload()
  }

  private func reload() {
    entries = folder.shares().filter { $0.machine == mac.machine.id }
  }
}
