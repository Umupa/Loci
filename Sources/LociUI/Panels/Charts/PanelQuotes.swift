import LociModel
import SwiftUI

/// Quotes, one line each: name and code, a small line of the day, the price, and the change in a red or
/// green block. The figures roll to new values, price or change, and change at once when motion is reduced.
struct PanelQuotes: View, Equatable {
  let quotes: [PanelQuote]
  @Environment(\.panelReadingsStore) private var readingsStore
  @Environment(\.panelReadingsHome) private var readingsHome
  @Environment(\.panelData) private var fallbackData
  @Environment(\.reducesMotion) private var reduceMotion

  /// What a line's figures roll on.
  struct Figures: Equatable {
    let price: Double?
    let change: Double?
  }

  nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
    lhs.quotes == rhs.quotes
  }

  static func motion(reducesMotion: Bool) -> Animation? {
    reducesMotion ? nil : .default
  }

  var body: some View {
    let data = PanelDataAccess(store: readingsStore, home: readingsHome, fallback: fallbackData)
    VStack(spacing: 0) {
      ForEach(Array(quotes.enumerated()), id: \.offset) { index, quote in
        if index > 0 { Rectangle().fill(Palette.line).frame(height: Size.hairline) }
        line(quote, data: data).padding(.vertical, Spacing.xs)
      }
    }
  }

  private func line(_ quote: PanelQuote, data: PanelDataAccess) -> some View {
    let change = data.number(quote.change)
    let price = data.number(quote.price)
    let code = [quote.code, data.text(quote.asOf)].compactMap { $0 }.joined(separator: " · ")
    let sparkPoints = quote.spark.map { data.spark($0) } ?? []
    return HStack(spacing: 10) {
      VStack(alignment: .leading, spacing: 1) {
        Text(verbatim: quote.name).font(.system(size: 13.5, weight: .semibold)).foregroundStyle(Palette.ink)
        if !code.isEmpty {
          Text(verbatim: code).font(.system(size: 11.5)).monospacedDigit().foregroundStyle(Palette.inkFaint)
        }
      }
      .lineLimit(1)
      .frame(maxWidth: .infinity, alignment: .leading)
      PanelSpark(points: sparkPoints, change: change).equatable().frame(width: 58, height: 24)
      Text(verbatim: PanelFigures.number(price, style: PanelStyle(digits: quote.digits)))
        .font(.system(size: 13, weight: .semibold)).monospacedDigit().foregroundStyle(Palette.ink)
        .contentTransition(.numericText())
        .lineLimit(1).fixedSize()
      Text(verbatim: PanelFigures.change(change))
        .font(.system(size: 12.5, weight: .semibold)).monospacedDigit()
        .foregroundStyle(change == nil ? Palette.inkFaint : .white)
        .contentTransition(.numericText())
        .frame(minWidth: 62, minHeight: 24)
        .background(
          PanelFigures.block(change), in: .rect(cornerRadius: 7, style: .continuous))
    }
    .animation(Self.motion(reducesMotion: reduceMotion), value: Figures(price: price, change: change))
  }
}

/// A small line with a dotted mark where it started.
struct PanelSpark: View, Equatable {
  let points: [SourcePoint]
  let change: Double?

  nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
    lhs.points == rhs.points && lhs.change == rhs.change
  }

  var body: some View {
    Canvas { context, size in
      guard points.count > 1 else { return }
      var low = points[0].value
      var high = points[0].value
      for point in points.dropFirst() {
        if point.value < low { low = point.value }
        if point.value > high { high = point.value }
      }
      let y = { (value: Double) in size.height - 2 - CGFloat(panelShare(value, from: low, to: high)) * (size.height - 4)
      }
      let startY = y(points[0].value)
      var base = Path()
      base.move(to: CGPoint(x: 0, y: startY))
      base.addLine(to: CGPoint(x: size.width, y: startY))
      context.stroke(base, with: .color(Palette.inkFaint), style: StrokeStyle(lineWidth: 0.8, dash: [1.5, 2]))
      var line = Path()
      let step = size.width / CGFloat(points.count - 1)
      for (index, point) in points.enumerated() {
        let location = CGPoint(x: step * CGFloat(index), y: y(point.value))
        if index == 0 { line.move(to: location) } else { line.addLine(to: location) }
      }
      let tone = PanelFigures.tone(change ?? (points[points.count - 1].value - points[0].value))
      context.stroke(line, with: .color(tone), style: StrokeStyle(lineWidth: 1.4, lineCap: .round, lineJoin: .round))
    }
  }
}
