import LociGlance
import LociModel
import SwiftUI

/// What is held against what was meant: a ring of the shares held with the total in its middle, and a line for
/// each share, the ones drifted from their target in amber.
struct AllocationRow: View {
  @Environment(\.panelContext) private var context
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  let allocation: PanelAllocation
  @State private var grown = false

  /// Amber, ink, pale amber, brown and gray: each share its own, told apart in light and in dark alike.
  private static let tones: [Tone] = [
    Ink.accent, Ink.ink, Tone(dark: 0xF6D9A6, light: 0xF0C987), Tone(dark: 0xA8691A, light: 0x8A520C),
    Tone(dark: 0x6F6A63, light: 0xA9A49C),
  ]

  var body: some View {
    let slices = allocation.slices.map {
      (slice: $0, actual: context.number($0.actual), target: context.number($0.target))
    }
    HStack(spacing: 22) {
      ZStack {
        ring(slices.map { $0.actual ?? 0 }, width: 16)
        VStack(spacing: 2) {
          if let total = context.number(allocation.total) {
            Text(verbatim: Figures.number(total, style: allocation.style, defaultDigits: 1))
              .font(.system(size: 19, weight: .semibold)).foregroundStyle(Ink.ink)
          }
          if let change = context.number(allocation.change) {
            Text(verbatim: Figures.change(change)).font(Typeface.monoSmall).foregroundStyle(Figures.tone(change))
          }
        }
        .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .padding(28)
      }
      .frame(width: 132, height: 132)
      VStack(alignment: .leading, spacing: 9) {
        ForEach(Array(slices.enumerated()), id: \.offset) { index, entry in
          legend(entry.slice, actual: entry.actual, target: entry.target, tone: Self.tones[index % Self.tones.count])
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
    .padding(.vertical, 4)
    .padding(.horizontal, 2)
    .onAppear {
      withAnimation(reduceMotion ? nil : .timingCurve(0.2, 0.9, 0.3, 1, duration: 1.1)) { grown = true }
    }
  }

  private func ring(_ shares: [Double], width: CGFloat) -> some View {
    let total = max(shares.reduce(0, +), 1)
    return ZStack {
      ForEach(Array(shares.enumerated()), id: \.offset) { index, share in
        let start = shares.prefix(index).reduce(0, +) / total
        let end = start + max(share / total - 0.012, 0)
        Circle()
          .inset(by: width / 2)
          .trim(from: start, to: grown || reduceMotion ? end : start)
          .stroke(Self.tones[index % Self.tones.count], style: StrokeStyle(lineWidth: width, lineCap: .butt))
          .rotationEffect(.degrees(-90))
      }
    }
  }

  private func legend(_ slice: PanelSlice, actual: Double?, target: Double?, tone: Tone) -> some View {
    let drifted = actual.map { allocation.drifted(actual: $0, target: target) } ?? false
    return HStack(spacing: 9) {
      RoundedRectangle(cornerRadius: 3).fill(tone).frame(width: 9, height: 9)
      Text(verbatim: slice.name).foregroundStyle(Ink.ink).lineLimit(1)
      Spacer(minLength: 4)
      Text(verbatim: Figures.number(actual, style: PanelStyle(format: .percent), defaultDigits: 0))
        .font(.system(size: 14, weight: .medium, design: .monospaced))
        .foregroundStyle(drifted ? Ink.accentInk : Ink.inkMuted)
    }
    .font(.system(size: 15))
  }
}
