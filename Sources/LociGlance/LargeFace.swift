import LociModel
import SwiftUI

/// One block of the large widget, in the order it is drawn.
public enum LargeBlock: Hashable, Sendable {
  case sentence(String)
  case cells([PanelCell])
  case prominent(title: String, subtitle: String?)
  /// An item, with the person's note or the companion's reason under it.
  case item(section: String, PanelItem, detail: String?)
  case line(String)
  /// Another home panel, when the chosen one leaves room: its title and what a line says of it.
  case next(GlancePanel, summary: String)
}

extension PanelFace {
  /// How many lines the large widget has room for under the panel's title.
  public static let largeRoom = 13

  /// The large widget: everything the panel has that a widget draws, in its own order, until the room is used;
  /// a short panel leaves the rest to the home panels after it.
  public static func large(_ panel: GlancePanel, then following: [GlancePanel], room: Int = largeRoom) -> [LargeBlock] {
    var blocks: [LargeBlock] = []
    var left = room
    func take(_ block: LargeBlock, cost: Int) -> Bool {
      guard cost <= left else { return false }
      blocks.append(block)
      left -= cost
      return true
    }
    rows: for row in panel.rows {
      switch row {
      case .sentence(let text):
        guard take(.sentence(text), cost: min(3, max(1, (text.count + 21) / 22))) else { break rows }
      case .cells(let cells):
        guard take(.cells(Array(cells.prefix(3))), cost: 2) else { break rows }
      case .prominent(let title, let subtitle):
        guard take(.prominent(title: title, subtitle: subtitle), cost: subtitle == nil ? 2 : 3) else { break rows }
      case .items(let section, _, let items):
        for item in items.filter({ !$0.done }) + items.filter(\.done) {
          let detail = item.done ? nil : item.note ?? item.why
          guard take(.item(section: section, item, detail: detail), cost: detail == nil ? 1 : 2) else { break rows }
        }
      case .lines(let lines):
        for line in lines {
          guard take(.line(line), cost: 1) else { break rows }
        }
      }
    }
    for other in following {
      guard take(.next(other, summary: summary(other)), cost: 2) else { break }
    }
    return blocks
  }
}

/// The large widget's blocks, drawn under the panel's title.
struct LargeFace<Check: View>: View {
  let blocks: [LargeBlock]
  let check: (String, PanelItem) -> Check

  var body: some View {
    VStack(alignment: .leading, spacing: 9) {
      ForEach(Array(blocks.enumerated()), id: \.offset) { index, block in
        view(of: block, after: index > 0 ? blocks[index - 1] : nil)
      }
    }
  }

  @ViewBuilder private func view(of block: LargeBlock, after previous: LargeBlock?) -> some View {
    switch block {
    case .sentence(let text):
      Text(LocalizedStringKey(text)).font(.system(size: 15, weight: .medium)).foregroundStyle(Ink.ink).lineLimit(3)
    case .cells(let cells):
      HStack(spacing: 8) {
        ForEach(Array(cells.enumerated()), id: \.offset) { _, cell in
          VStack(alignment: .leading, spacing: 2) {
            Text(cell.label).font(.system(size: 11)).foregroundStyle(Ink.inkMuted).lineLimit(1)
            Text(cell.value).font(.system(size: 18, weight: .semibold).monospacedDigit()).foregroundStyle(Ink.ink)
              .lineLimit(1).minimumScaleFactor(0.6)
          }
          .padding(.horizontal, 10).padding(.vertical, 7)
          .frame(maxWidth: .infinity, alignment: .leading)
          .background(Ink.nest, in: .rect(cornerRadius: 12, style: .continuous))
        }
      }
    case .prominent(let title, let subtitle):
      VStack(alignment: .leading, spacing: 2) {
        Text(title).font(.system(size: 22, weight: .semibold)).foregroundStyle(Ink.ink).lineLimit(2)
        if let subtitle { Text(subtitle).font(.system(size: 13)).foregroundStyle(Ink.inkMuted).lineLimit(1) }
      }
    case .item(let section, let item, let detail):
      HStack(alignment: .firstTextBaseline, spacing: 8) {
        check(section, item)
        VStack(alignment: .leading, spacing: 1) {
          Text(item.text).font(.system(size: 14)).strikethrough(item.done)
            .foregroundStyle(item.done ? AnyShapeStyle(Ink.inkFaint) : AnyShapeStyle(Ink.ink)).lineLimit(1)
          if let detail { Text(detail).font(.system(size: 12)).foregroundStyle(Ink.inkFaint).lineLimit(1) }
        }
      }
    case .line(let line):
      Text(line).font(.system(size: 14)).foregroundStyle(Ink.ink).lineLimit(1)
    case .next(let panel, let summary):
      VStack(alignment: .leading, spacing: 3) {
        if let previous, !previous.isNext { Rectangle().fill(Ink.line).frame(height: 0.5).padding(.bottom, 6) }
        Text(panel.title).font(.system(size: 12, weight: .semibold)).foregroundStyle(Ink.inkMuted).lineLimit(1)
        Text(summary).font(.system(size: 14)).foregroundStyle(Ink.ink).lineLimit(1)
      }
    }
  }
}

extension LargeBlock {
  fileprivate var isNext: Bool {
    if case .next = self { true } else { false }
  }
}
