import Foundation
import LociModel

/// An item ticked in a widget, waiting for the app to tell the Mac: the item as it should be afterwards.
public struct PanelTick: Hashable, Codable, Sendable {
  public let machine: MachineID
  public let panel: PanelRef
  /// The items section of the panel the item is in.
  public let section: String
  public let item: PanelItem

  public init(machine: MachineID, panel: PanelRef, section: String, item: PanelItem) {
    self.machine = machine
    self.panel = panel
    self.section = section
    self.item = item
  }

  func isSameItem(as other: PanelTick) -> Bool {
    machine == other.machine && panel == other.panel && item.id == other.item.id
  }
}

extension MachineFolder {
  var glanceFile: URL { root.appending(path: "glance.json") }
  var ticksFile: URL { root.appending(path: "ticks.json") }

  /// What the widgets show, as the app last wrote it.
  public func glance() -> Data? {
    read(glanceFile)
  }

  public func keepGlance(_ glance: Data) throws {
    try write(glance, to: glanceFile)
  }

  /// The ticks waiting, oldest first. An unreadable file waits for nothing.
  public func ticks() -> [PanelTick] {
    read(ticksFile).flatMap { try? JSONDecoder().decode([PanelTick].self, from: $0) } ?? []
  }

  /// Adds a tick, replacing one waiting for the same item: only how it was left matters.
  public func queue(_ tick: PanelTick) throws {
    try changeTicks { ticks in ticks.filter { !$0.isSameItem(as: tick) } + [tick] }
  }

  /// Takes away ticks that were sent or cannot be.
  public func clear(_ sent: [PanelTick]) throws {
    try changeTicks { ticks in ticks.filter { !sent.contains($0) } }
  }

  /// The app and its widgets each change the queue, so a change holds the file against the other while it reads
  /// and writes.
  private func changeTicks(_ change: ([PanelTick]) -> [PanelTick]) throws {
    var failure: (any Error)?
    var coordination: NSError?
    NSFileCoordinator().coordinate(writingItemAt: ticksFile, options: .forMerging, error: &coordination) { file in
      do {
        let current = read(file).flatMap { try? JSONDecoder().decode([PanelTick].self, from: $0) } ?? []
        try write(JSONEncoder().encode(change(current)), to: file)
      } catch {
        failure = error
      }
    }
    if let error = coordination ?? failure { throw error }
  }
}

/// Sends the ticks waiting for a Mac, in order, once the app reaches it.
public enum TickSender {
  /// Each tick becomes the item's edit. A tick the Mac takes, or answers as gone or unknown, leaves the queue;
  /// the first that finds the Mac offline stops the sending, and it and the rest wait for the next time.
  public static func send(from folder: MachineFolder, on machine: MachineID, to host: any LociModel.Host) async {
    var finished: [PanelTick] = []
    for tick in folder.ticks() where tick.machine == machine {
      do throws(HostError) {
        _ = try await host.run(EditPanel(tick.panel, .put(tick.item, section: tick.section, at: nil)))
        finished.append(tick)
      } catch .offline {
        break
      } catch .notFound, .invalidRequest, .olderMac {
        finished.append(tick)
      } catch {
        continue
      }
    }
    try? folder.clear(finished)
  }
}
