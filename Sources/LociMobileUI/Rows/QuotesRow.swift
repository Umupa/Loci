import LociGlance
import LociModel
import SwiftUI

/// Quotes, one line each: name and code, a small line of the day, the price, and the change in red or green.
struct QuotesRow: View {
  @Environment(\.panelContext) private var context
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  let quotes: [PanelQuote]

  var body: some View {
    VStack(spacing: 0) {
      ForEach(Array(quotes.enumerated()), id: \.offset) { index, quote in
        if index > 0 { Rectangle().fill(Ink.line).frame(height: Metrics.hairline) }
        line(quote).padding(.vertical, 11).padding(.horizontal, 2)
      }
    }
  }

  private func line(_ quote: PanelQuote) -> some View {
    let price = context.number(quote.price)
    let change = context.number(quote.change)
    let code = [quote.code, context.text(quote.asOf)].compactMap { $0 }.joined(separator: " · ")
    return HStack(spacing: 8) {
      VStack(alignment: .leading, spacing: 1) {
        Text(verbatim: quote.name).font(.system(size: 15, weight: .medium)).foregroundStyle(Ink.ink)
        if !code.isEmpty { Text(verbatim: code).font(Typeface.monoTiny).foregroundStyle(Ink.inkFaint) }
      }
      .lineLimit(1)
      .frame(maxWidth: .infinity, alignment: .leading)
      Spark(points: SourceHistory.cut(context.points(quote.spark), to: .day, most: 60), change: change)
        .frame(width: 66, height: 26)
      Text(verbatim: Figures.number(price, style: PanelStyle(digits: quote.digits)))
        .font(Typeface.mono).foregroundStyle(Ink.ink)
        .contentTransition(.numericText())
        .frame(width: 86, alignment: .trailing)
      Text(verbatim: Figures.change(change))
        .font(Typeface.mono).foregroundStyle(Figures.tone(change))
        .contentTransition(.numericText())
        .frame(width: 70, alignment: .trailing)
    }
    .lineLimit(1)
    .minimumScaleFactor(0.8)
    .animation(reduceMotion ? nil : .default, value: [price, change])
    .accessibilityElement(children: .combine)
  }
}

/// A small line of the day, ending in a dot, red when it ends up and green when down.
struct Spark: View {
  @Environment(\.colorScheme) private var scheme
  let points: [SourcePoint]
  let change: Double?

  var body: some View {
    let tone = Figures.tone(change ?? points.last.flatMap { last in points.first.map { last.value - $0.value } })
      .color(in: scheme)
    Canvas { context, size in
      let values = points.map(\.value)
      guard let low = values.min(), let high = values.max(), values.count > 1 else { return }
      let spot = { (index: Int) in
        CGPoint(
          x: size.width * CGFloat(index) / CGFloat(values.count - 1),
          y: size.height - 2 - CGFloat(Figures.share(values[index], from: low, to: high)) * (size.height - 4))
      }
      var line = Path()
      line.move(to: spot(0))
      for index in values.indices.dropFirst() { line.addLine(to: spot(index)) }
      context.stroke(line, with: .color(tone), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
      let end = spot(values.count - 1)
      context.fill(Path(ellipseIn: CGRect(x: end.x - 2.2, y: end.y - 2.2, width: 4.4, height: 4.4)), with: .color(tone))
    }
    .accessibilityHidden(true)
  }
}
