import Foundation
import LociModel

/// The paired Macs and the one this device shows: the one chosen last while it is paired, otherwise the first
/// paired; none only when no Mac is paired.
public struct ShownMacs: Hashable, Sendable {
  public let macs: [PairedMachine]
  public let current: PairedMachine?

  public init(macs: [PairedMachine], chosen: MachineID?) {
    self.macs = macs
    current = macs.first { $0.id == chosen } ?? macs.first
  }
}

extension PairedMacs {
  /// The paired Macs with the one shown, again whenever either changes.
  public nonisolated func shown() -> AsyncStream<ShownMacs> {
    let (shown, continuation) = AsyncStream.makeStream(of: ShownMacs.self, bufferingPolicy: .bufferingNewest(1))
    let watching = Task {
      for await macs in self.macs() { continuation.yield(ShownMacs(macs: macs, chosen: await self.chosen)) }
      continuation.finish()
    }
    continuation.onTermination = { _ in watching.cancel() }
    return shown
  }

  /// Shows `machine` from now on, after a restart too. A Mac that is not paired changes nothing.
  public func choose(_ machine: MachineID) {
    guard peers.contains(where: { $0.machine.id == machine }) else { return }
    keepChosen(machine)
    publishRoster()
  }

  func keepChosen(_ machine: MachineID?) {
    chosen = machine
    do {
      try folder.saveChosenMac(machine)
    } catch {
      Self.log.error("could not keep the chosen Mac: \(error.localizedDescription, privacy: .public)")
    }
  }
}

extension MachineFolder {
  var chosenMacFile: URL { root.appending(path: "chosen-mac.json") }

  /// The Mac this device showed last; `nil` when none was chosen or the file cannot be read.
  public func chosenMac() -> MachineID? {
    read(chosenMacFile).flatMap { try? JSONDecoder().decode(MachineID.self, from: $0) }
  }

  func saveChosenMac(_ machine: MachineID?) throws {
    guard let machine else { return try remove(chosenMacFile) }
    try write(JSONEncoder().encode(machine), to: chosenMacFile)
  }
}
