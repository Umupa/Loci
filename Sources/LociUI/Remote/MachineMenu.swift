import LociModel
import SwiftUI

/// The menu rising from the sidebar's foot: this Mac, the paired ones each ending in the mark of its route, and
/// adding another.
struct MachineMenu: View {
  enum Entry: Hashable {
    case machine(MachineID)
    case add
  }

  let roster: Roster
  let current: MachineID
  let choose: (Entry) -> Void
  let close: () -> Void

  var body: some View {
    GlassMenu(entries: entries, choose: choose, close: close)
  }

  private var entries: [GlassMenuEntry<Entry>] {
    [item(roster.this, enabled: true), .separator]
      + roster.paired.map {
        item($0.machine, enabled: $0.link != .offline && $0.link != .away, accessory: .route($0.link.route))
      }
      + [.separator, .item(GlassMenuItem(id: .add, title: Text(.loci("remote.addMac"))))]
  }

  /// The lines that can be chosen, in order.
  var items: [GlassMenuItem<Entry>] {
    entries.compactMap {
      if case .item(let item) = $0 { return item }
      return nil
    }
  }

  private func item(_ machine: Machine, enabled: Bool, accessory: GlassMenuAccessory? = nil) -> GlassMenuEntry<Entry> {
    .item(
      GlassMenuItem(
        id: .machine(machine.id), title: Text(verbatim: machine.name), symbol: Symbols.machine(machine.model),
        checked: machine.id == current, enabled: enabled, accessory: accessory))
  }
}
