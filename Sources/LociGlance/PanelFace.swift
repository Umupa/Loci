import Foundation
import LociModel

/// What each widget size shows of a panel.
public enum PanelFace: Hashable, Sendable {
  case items(section: String, [PanelItem])
  case prominent(title: String, subtitle: String?)
  case cell(PanelCell)
  case sentence(String)
  case ring(done: Int, of: Int)
  case value(String, label: String)
  case initial(String)

  /// The small widget: the panel's strongest thing.
  public static func small(_ panel: GlancePanel) -> PanelFace {
    if let (section, items) = firstItems(panel) { return .items(section: section, Array(items.prefix(3))) }
    for row in panel.rows {
      if case .prominent(let title, let subtitle) = row { return .prominent(title: title, subtitle: subtitle) }
    }
    if let cell = firstCell(panel) { return .cell(cell) }
    return .sentence(sentence(panel))
  }

  /// The round lock-screen widget: how many items are done, otherwise the first number, otherwise the title's
  /// first letter.
  public static func circular(_ panel: GlancePanel) -> PanelFace {
    if let (_, items) = firstItems(panel), !items.isEmpty {
      return .ring(done: items.filter(\.done).count, of: items.count)
    }
    if let cell = firstCell(panel) { return .value(cell.value, label: cell.label) }
    return .initial(String(panel.title.prefix(1)).uppercased())
  }

  /// The first lines a widget with room for `room` shows under the sentence: items first, then a list's lines.
  public static func lines(_ panel: GlancePanel, room: Int) -> [String] {
    for row in panel.rows {
      switch row {
      case .items(_, _, let items): return items.prefix(room).map(\.text)
      case .lines(let lines): return Array(lines.prefix(room))
      default: continue
      }
    }
    return []
  }

  /// The panel's first sentence without its bold marks, for places that draw plain text.
  public static func sentence(_ panel: GlancePanel) -> String {
    for row in panel.rows {
      if case .sentence(let text) = row { return text.replacingOccurrences(of: "**", with: "") }
    }
    return ""
  }

  /// What a line of text says of the panel: its sentence, otherwise how many items are done, otherwise its first
  /// lines.
  public static func summary(_ panel: GlancePanel) -> String {
    let said = sentence(panel)
    if !said.isEmpty { return said }
    if case .ring(let done, let total) = circular(panel) { return "\(done)/\(total)" }
    return lines(panel, room: 2).joined(separator: " · ")
  }

  /// The panel's first sentence as written, with its bold marks for `Text` to draw.
  public static func sentenceMarkdown(_ panel: GlancePanel) -> String {
    for row in panel.rows {
      if case .sentence(let text) = row { return text }
    }
    return ""
  }

  /// The panel's first section of items that can be ticked, its items in the order they show.
  public static func firstItems(_ panel: GlancePanel) -> (String, [PanelItem])? {
    for row in panel.rows {
      if case .items(let section, true, let items) = row { return (section, ItemOrder.shown(items)) }
    }
    return nil
  }

  static func firstCell(_ panel: GlancePanel) -> PanelCell? {
    for row in panel.rows {
      if case .cells(let cells) = row, let first = cells.first { return first }
    }
    return nil
  }
}
