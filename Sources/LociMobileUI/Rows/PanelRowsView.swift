import LociGlance
import LociModel
import SwiftUI

/// A panel's rows, each a fixed component Loci only fills.
struct PanelRowsView: View, Equatable {
  let rows: [PanelRow]

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
        view(of: row)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  @ViewBuilder private func view(of row: PanelRow) -> some View {
    switch row {
    case .sentence(let text): SentenceRow(text: text).padding(.bottom, 14)
    case .cells(let cells): CellsRow(cells: cells).padding(.bottom, 10)
    case .label(let text):
      Text(verbatim: text).font(Typeface.label).foregroundStyle(Ink.ink)
        .padding(.top, 6).padding(.bottom, 8).padding(.horizontal, 2)
    case .list(let lines): ListRow(lines: lines).padding(.bottom, 10)
    case .prominent(let title, let subtitle): ProminentRow(title: title, subtitle: subtitle).padding(.bottom, 12)
    case .bars(let bars): BarsRow(bars: bars).padding(.bottom, 12)
    case .picture(let url, let link): PictureRow(url: url, link: link).padding(.bottom, 12)
    case .items(let section): ItemsRow(section: section).padding(.bottom, 4)
    case .quotes(let quotes): QuotesRow(quotes: quotes).padding(.bottom, 8)
    case .line(let chart): LineRow(chart: chart).padding(.bottom, 12)
    case .ruler(let ruler): RulerRow(ruler: ruler).padding(.vertical, 6)
    case .allocation(let allocation): AllocationRow(allocation: allocation).padding(.bottom, 10)
    case .heat(let tiles): HeatRow(tiles: tiles).padding(.bottom, 10)
    case .candles(let candles): CandlesRow(candles: candles).padding(.bottom, 10)
    case .zones(let zones): ZonesRow(zones: zones).padding(.bottom, 10)
    }
  }
}
