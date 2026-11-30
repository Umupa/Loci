import Foundation
import LociModel

@testable import LociGlance

enum Samples {
  static let now = Timestamp(millisecondsSince1970: 1_800_000_000_000)
  static let mac = Machine(id: MachineID(publicKey: Data(repeating: 1, count: 32)), name: "MacBook Pro", model: .laptop)

  static func at(minutes: Int64) -> Timestamp {
    Timestamp(millisecondsSince1970: now.millisecondsSince1970 + minutes * 60_000)
  }

  static func panel(_ name: String, rows: [PanelRow], sources: [String] = []) -> Panel {
    Panel(name: name, title: name.capitalized, sources: sources, follow: name, body: .rows(rows))
  }

  static func items(_ done: [Bool]) -> PanelItems {
    PanelItems(
      id: "today", checks: true,
      items: done.enumerated().map {
        PanelItem(id: "i\($0.offset)", text: "item \($0.offset)", by: .you, done: $0.element)
      })
  }

  static func card(
    _ what: String, deadline: Timestamp?, place: NextUp.Place = .new, execution: NextUp.Execution = .waiting
  ) -> NextUp {
    NextUp(
      id: EntityID(), home: .chat, key: what, kind: .ask(question: what), what: what, place: place,
      execution: execution, shownAt: at(minutes: -60), deadline: deadline)
  }

  static func glance(
    _ slots: [PanelSlot], order: [PanelPlace] = [], cards: [NextUp] = [], avatar: Data? = nil
  ) -> Glance {
    Glance.make(
      mac: mac, online: true, companion: "Loci", avatar: avatar, column: PanelColumn(slots: slots), order: order,
      cards: cards, at: now)
  }
}
