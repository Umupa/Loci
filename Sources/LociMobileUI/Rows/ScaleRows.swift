import LociGlance
import LociModel
import SwiftUI

/// Where a value stands in its history: the value large, and an amber knob on a ruler that runs from green at
/// the lowest to red at the highest.
struct RulerRow: View {
  @Environment(\.panelContext) private var context
  @Environment(\.colorScheme) private var scheme
  let ruler: PanelRuler

  var body: some View {
    let share = context.number(ruler.share)
    VStack(alignment: .leading, spacing: 0) {
      HStack(alignment: .firstTextBaseline) {
        Text(verbatim: ruler.label).font(.system(size: 15)).foregroundStyle(Ink.inkMuted).lineLimit(1)
        Spacer(minLength: 8)
        Text(verbatim: Figures.number(context.number(ruler.value), style: ruler.style))
          .font(.system(size: 22, weight: .semibold, design: .monospaced)).foregroundStyle(Ink.ink)
      }
      GeometryReader { track in
        Capsule()
          .fill(
            LinearGradient(
              stops: [
                .init(color: Ink.fall.color(in: scheme).opacity(0.4), location: 0),
                .init(color: Ink.fillStrong.color(in: scheme), location: 0.32),
                .init(color: Ink.fillStrong.color(in: scheme), location: 0.68),
                .init(color: Ink.rise.color(in: scheme).opacity(0.4), location: 1),
              ], startPoint: .leading, endPoint: .trailing)
          )
          .frame(height: 8)
          .overlay(alignment: .leading) {
            if let share {
              Circle().fill(Ink.accent)
                .overlay(Circle().stroke(Ink.nest, lineWidth: 3))
                .shadow(color: .black.opacity(0.3), radius: 3, y: 2)
                .frame(width: 16, height: 16)
                .offset(x: track.size.width * min(max(share, 0), 1) - 8)
            }
          }
          .frame(maxHeight: .infinity)
      }
      .frame(height: 16)
      .padding(.top, 12)
      .padding(.bottom, 7)
      HStack {
        Text(verbatim: Figures.number(context.number(ruler.low), style: ruler.style))
        Spacer()
        Text(verbatim: Figures.number(context.number(ruler.high), style: ruler.style))
      }
      .font(Typeface.monoTiny).foregroundStyle(Ink.inkFaint)
    }
    .padding(.horizontal, 16)
    .padding(.top, 14)
    .padding(.bottom, 12)
    .nestFace()
    .accessibilityElement(children: .combine)
  }
}

/// A bar cut into zones, such as a premium's 0–3–10–20%, with where each line's value falls on it.
struct ZonesRow: View {
  @Environment(\.panelContext) private var context
  let zones: PanelZones

  var body: some View {
    VStack(spacing: 12) {
      ForEach(Array(zones.rows.enumerated()), id: \.offset) { _, row in
        let value = context.number(row.value)
        VStack(alignment: .leading, spacing: 6) {
          HStack(alignment: .firstTextBaseline) {
            Text(verbatim: row.name).font(.system(size: 15, weight: .medium)).foregroundStyle(Ink.ink)
            if let note = row.note { Text(verbatim: note).font(Typeface.small).foregroundStyle(Ink.inkFaint) }
            Spacer(minLength: 6)
            Text(verbatim: Figures.number(value, style: zones.style)).font(Typeface.mono).foregroundStyle(Ink.ink)
          }
          .lineLimit(1)
          bar(value)
        }
      }
      HStack {
        ForEach(Array(zones.stops.enumerated()), id: \.offset) { index, stop in
          if index > 0 { Spacer(minLength: 0) }
          Text(verbatim: Figures.stop(stop, style: zones.style))
        }
      }
      .font(Typeface.monoTiny).foregroundStyle(Ink.inkFaint)
    }
    .padding(.horizontal, 2)
  }

  private func bar(_ value: Double?) -> some View {
    let low = zones.stops.first ?? 0
    let high = zones.stops.last ?? 1
    let inner = Array(zones.stops.dropFirst().dropLast())
    return GeometryReader { track in
      ZStack(alignment: .leading) {
        Capsule().fill(Ink.fillStrong).frame(height: 6)
        ForEach(inner, id: \.self) { stop in
          Rectangle().fill(Ink.card).frame(width: 2, height: 6)
            .offset(x: track.size.width * Figures.share(stop, from: low, to: high) - 1)
        }
        if let value {
          Circle().fill(Ink.accent).frame(width: 12, height: 12)
            .offset(x: track.size.width * Figures.share(value, from: low, to: high) - 6)
        }
      }
      .frame(maxHeight: .infinity)
    }
    .frame(height: 12)
  }
}
