import Foundation
import LociClient
import LociModel

/// Hands a shared link to the Mac after the share sheet has closed. The system keeps an extension running past
/// its sheet only inside `performExpiringActivity`, whose block must hold its thread until the work is done; the
/// semaphore here is that hold, and nowhere else may block a thread. At most `patience` is spent; whatever is
/// not delivered by then waits in the queue for the app.
enum ExpiringDelivery {
  static let patience = 8.0

  static func deliver(_ id: EntityID, from folder: MachineFolder, relay: URL, phone name: String) {
    ProcessInfo.processInfo.performExpiringActivity(withReason: "Keeping a shared link in Loci") { expired in
      guard !expired else { return }
      let finished = DispatchSemaphore(value: 0)
      Task {
        await attempt(id, from: folder, relay: relay, phone: name)
        finished.signal()
      }
      _ = finished.wait(timeout: .now() + patience)
    }
  }

  /// Opens the Mac the link is for, as the app would, waits for it to connect, and sends the link.
  private static func attempt(_ id: EntityID, from folder: MachineFolder, relay: URL, phone name: String) async {
    guard let link = folder.shares().first(where: { $0.id == id }),
      let paired = PairedMacs.onThisPhone(named: name, relay: relay, folder: folder)
    else { return }
    await paired.start()
    for await macs in paired.macs() where macs.first(where: { $0.machine.id == link.machine })?.link == .connected {
      break
    }
    await ShareSender.deliver(id, from: folder, to: paired.open(link.machine))
    await paired.stop()
  }
}
