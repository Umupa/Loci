import Foundation
import LociModel

extension Glance {
  /// The glance of what the app shows: the home column in this phone's own order, its next-up cards, and the
  /// companion. `avatar` is left out when it is larger than `largestAvatar`.
  public static func make(
    mac: Machine, online: Bool, companion: String, avatar: Data?, column: PanelColumn?, order: [PanelPlace],
    cards: [NextUp], at now: Timestamp
  ) -> Glance {
    let slots = PanelOrder.arranged(column?.slots ?? [], by: order)
    return Glance(
      mac: mac, online: online, companion: companion,
      avatar: avatar.flatMap { $0.count <= largestAvatar ? $0 : nil },
      panels: Array(slots.compactMap(GlancePanel.init).prefix(mostPanels)),
      deadlines: cards.compactMap(GlanceDeadline.init).sorted { ($0.deadline, $0.id) < ($1.deadline, $1.id) },
      writtenAt: now)
  }

  /// The glance with items replaced by how the person ticked them in a widget, until the Mac's own copy says so.
  /// Ticks for panels the glance does not have are passed over.
  public func applying(_ ticked: [PanelRef: [PanelItem]]) -> Glance {
    Glance(
      mac: mac, online: online, companion: companion, avatar: avatar,
      panels: panels.map { panel in ticked[panel.ref].map(panel.applying) ?? panel }, deadlines: deadlines,
      writtenAt: writtenAt)
  }
}

extension GlancePanel {
  init?(_ slot: PanelSlot) {
    switch slot {
    case .reading: return nil
    case .panel(let panel): self.init(panel, home: .chat)
    case .pinned(let project, let panel): self.init(panel, home: Home(project))
    }
  }

  init(_ panel: Panel, home: Home) {
    let rows: [PanelRow] =
      switch panel.body {
      case .rows(let rows): rows
      case .pages(let pages): pages.first?.rows ?? []
      }
    self.init(
      ref: PanelRef(panel.name, in: home), title: panel.title, source: panel.sources.first,
      rows: rows.compactMap(GlanceRow.init))
  }

  func applying(_ ticked: [PanelItem]) -> GlancePanel {
    let byID = Dictionary(ticked.map { ($0.id, $0) }) { _, last in last }
    return GlancePanel(
      ref: ref, title: title, source: source,
      rows: rows.map { row in
        guard case .items(let section, let checks, let items) = row else { return row }
        return .items(section: section, checks: checks, items.map { byID[$0.id] ?? $0 })
      })
  }
}

extension GlanceRow {
  init?(_ row: PanelRow) {
    switch row {
    case .sentence(let text): self = .sentence(text)
    case .cells(let cells): self = .cells(cells)
    case .prominent(let title, let subtitle): self = .prominent(title: title, subtitle: subtitle)
    case .list(let lines): self = .lines(lines.prefix(Glance.mostLines).map(\.title))
    case .items(let items): self = .items(section: items.id, checks: items.checks, items.items)
    case .label, .bars, .picture, .quotes, .line, .ruler, .allocation, .heat, .candles, .zones: return nil
    }
  }
}

extension GlanceDeadline {
  /// The card, if it has a deadline and is still to be done: not declined, not being started, and not an
  /// approval already under way.
  init?(_ card: NextUp) {
    guard let deadline = card.deadline, card.execution == .waiting else { return nil }
    switch card.place {
    case .new, .kept, .later: break
    case .declined, .starting, .started: return nil
    }
    self.init(id: card.id, what: card.what, deadline: deadline, since: card.shownAt)
  }
}
