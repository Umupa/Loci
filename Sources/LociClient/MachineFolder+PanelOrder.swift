import Foundation
import LociModel

extension MachineFolder {
  /// This device's own order of the panels of one Mac, kept beside what is cached of it and forgotten with it.
  public func panelOrder(on machine: MachineID) -> FolderPanelOrder {
    FolderPanelOrder(folder: self, file: cacheFolder(of: machine).appending(path: "panel-order.json"))
  }
}

/// The panel orders of one Mac, by home, in one small file. An unreadable file is no order at all: the panels
/// fall back to the Mac's own order. Parsed orders stay cached in memory and re-read only when the file changes.
public struct FolderPanelOrder: PanelOrdering {
  let folder: MachineFolder
  let file: URL

  public func order(of home: Home) -> [PanelPlace] {
    orders()[home.folder] ?? []
  }

  public func keep(_ order: [PanelPlace], of home: Home) throws {
    var orders = orders()
    orders[home.folder] = order.isEmpty ? nil : order
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    try folder.write(encoder.encode(orders), to: file)
    folder.panelOrders.store(orders, at: file, stamp: folder.fileStamp(file))
  }

  private func orders() -> [String: [PanelPlace]] {
    let stamp = folder.fileStamp(file)
    if let cached = folder.panelOrders.orders(at: file, stamp: stamp) {
      return cached
    }
    let decoded: [String: [PanelPlace]]
    if stamp == nil {
      decoded = [:]
    } else {
      decoded = folder.read(file).flatMap { try? JSONDecoder().decode([String: [PanelPlace]].self, from: $0) } ?? [:]
    }
    folder.panelOrders.store(decoded, at: file, stamp: stamp)
    return decoded
  }
}
