import Foundation
import LociModel

extension PairedMacs {
  /// Opens one Mac for a moment, as an extension or a notification's action does, and runs `body` on it once it is
  /// connected: at most `patience` is spent waiting for the connection. The connections close afterwards.
  public static func briefly(
    _ machine: MachineID, as name: String, relay: URL, folder: MachineFolder, patience: Duration = .seconds(8),
    _ body: @escaping @Sendable (any LociModel.Host) async -> Void
  ) async {
    await briefly(machine, as: name, optionalRelay: relay, folder: folder, patience: patience, body)
  }

  /// Opens one Mac for a moment using its remembered self-hosted relay, LAN discovery, or `optionalRelay`.
  public static func briefly(
    _ machine: MachineID, as name: String, optionalRelay: URL?, folder: MachineFolder, patience: Duration = .seconds(8),
    _ body: @escaping @Sendable (any LociModel.Host) async -> Void
  ) async {
    guard let paired = onThisPhone(named: name, optionalRelay: optionalRelay, folder: folder) else { return }
    await paired.start()
    let connected = await withTaskGroup(of: Bool.self) { group in
      group.addTask {
        for await macs in paired.macs() where macs.first(where: { $0.machine.id == machine })?.link.isConnected == true
        {
          return true
        }
        return false
      }
      group.addTask {
        try? await Task.sleep(for: patience)
        return false
      }
      let first = await group.next() ?? false
      group.cancelAll()
      return first
    }
    if connected { await body(paired.open(machine)) }
    await paired.stop()
  }
}
