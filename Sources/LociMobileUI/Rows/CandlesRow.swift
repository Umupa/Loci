import Charts
import LociGlance
import LociModel
import SwiftUI

/// Candles, the newest on the right, with dashed lines at the prices set to take profit or stop a loss.
struct CandlesRow: View {
  @Environment(\.panelContext) private var context
  @Environment(\.chartHeight) private var chartHeight
  @Environment(\.colorScheme) private var scheme
  let candles: PanelCandles
  @State private var width: CGFloat = 340

  var body: some View {
    let shown = self.shown
    let lines = candles.lines.compactMap { line in context.number(line.price).map { (line, $0) } }
    let prices = shown.flatMap { [$0.low, $0.high] } + lines.map(\.1)
    let low = prices.min() ?? 0
    let high = prices.max() ?? 1
    let pad = max((high - low) * 0.05, 0.01)
    let face = max(width / CGFloat(max(shown.count, 1)) * 0.64, 1)
    let rise = Ink.rise.color(in: scheme)
    let fall = Ink.fall.color(in: scheme)
    Chart {
      ForEach(Array(shown.enumerated()), id: \.offset) { index, candle in
        let tone = candle.close >= candle.open ? rise : fall
        RuleMark(x: .value("day", index), yStart: .value("low", candle.low), yEnd: .value("high", candle.high))
          .foregroundStyle(tone)
          .lineStyle(StrokeStyle(lineWidth: 1))
        RectangleMark(
          x: .value("day", index), yStart: .value("open", candle.open),
          yEnd: .value("close", candle.close == candle.open ? candle.open + pad * 0.05 : candle.close),
          width: .fixed(face)
        )
        .foregroundStyle(tone)
      }
      ForEach(Array(lines.enumerated()), id: \.offset) { _, entry in
        let tone = entry.0.kind == .take ? rise : fall
        RuleMark(y: .value("line", entry.1))
          .foregroundStyle(tone)
          .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
          .annotation(position: .overlay, alignment: .trailing) {
            Text(
              verbatim:
                "\(entry.0.name) \(Figures.number(entry.1, style: PanelStyle(digits: candles.digits), defaultDigits: 0))"
            )
            .font(.system(size: 11, weight: .semibold)).monospacedDigit()
            .foregroundStyle(tone)
            .padding(.horizontal, 6).frame(height: 20)
            .background(Ink.card, in: .rect(cornerRadius: 6, style: .continuous))
          }
      }
    }
    .chartXAxis(.hidden)
    .chartYAxis(.hidden)
    .chartXScale(domain: -0.5...(Double(max(shown.count, 1)) - 0.5))
    .chartYScale(domain: (low - pad)...(high + pad))
    .frame(height: chartHeight)
    .onGeometryChange(for: CGFloat.self, of: \.size.width) { width = $0 }
  }

  private var shown: [SourceCandle] {
    guard case .candles(let all) = context.value(candles.series) else { return [] }
    return Array(all.sorted { $0.at < $1.at }.suffix(SourceHistory.mostCandles))
  }
}
