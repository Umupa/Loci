import SwiftUI

/// The progress bar under a player: what has played in ink, the key points in amber, transparent chapter cuts
/// that adapt to any surface behind the bar, a hover preview pill with exact time, chapter and key point title,
/// and a knob to drag. While only the key points play, everything but them fades.
struct Scrubber: View {
  let timeline: Timeline
  let time: Duration
  var onlyKeyPoints = false
  let seek: (Duration) -> Void
  @State private var dragging: Double?
  @State private var hovering: Double?

  var body: some View {
    GeometryReader { frame in
      let width = frame.size.width
      let played = dragging ?? timeline.share(time)
      let previewShare = dragging ?? hovering
      ZStack(alignment: .topLeading) {
        Canvas { context, size in
          let w = size.width
          let track = Path(roundedRect: CGRect(x: 0, y: 9, width: w, height: 4), cornerRadius: 2)
          let playedPath = Path(roundedRect: CGRect(x: 0, y: 9, width: w * played, height: 4), cornerRadius: 2)
          context.opacity = onlyKeyPoints ? 0.3 : 1
          context.fill(track, with: .color(Palette.fillStrong))
          context.fill(playedPath, with: .color(Palette.ink.opacity(0.72)))
          context.opacity = 1
          context.blendMode = .clear
          for cut in timeline.cuts {
            context.fill(Path(CGRect(x: w * cut - 1.5, y: 8, width: 3, height: 6)), with: .color(.black))
          }
          for span in timeline.keyPoints {
            let spanW = max(4, w * (span.upperBound - span.lowerBound))
            let gap = Path(
              roundedRect: CGRect(x: w * span.lowerBound - 2, y: 5, width: spanW + 4, height: 12), cornerRadius: 4)
            context.fill(gap, with: .color(.black))
          }
          context.blendMode = .normal
          for span in timeline.keyPoints {
            let spanW = max(4, w * (span.upperBound - span.lowerBound))
            let bar = Path(
              roundedRect: CGRect(x: w * span.lowerBound, y: 7, width: spanW, height: 8), cornerRadius: 3)
            context.fill(bar, with: .color(Palette.Active.fill))
          }
        }
        .frame(width: width, height: Size.scrubberHeight)
        Circle()
          .fill(.white)
          .overlay(Circle().strokeBorder(.black.opacity(0.18), lineWidth: Size.hairline))
          .shadow(color: .black.opacity(0.25), radius: 2, y: 1)
          .frame(width: Size.knob, height: Size.knob)
          .offset(x: width * played - Size.knob / 2, y: 5)
      }
      .frame(width: width, height: Size.scrubberHeight, alignment: .topLeading)
      .contentShape(Rectangle())
      .overlay(alignment: .topLeading) {
        if let previewShare, timeline.length > .zero {
          ScrubberPreview(
            timeline: timeline, share: previewShare, barWidth: width
          )
          .allowsHitTesting(false)
        }
      }
      .onContinuousHover { phase in
        switch phase {
        case .active(let location):
          hovering = min(max(location.x / max(width, 1), 0), 1)
        case .ended:
          hovering = nil
        }
      }
      .gesture(
        DragGesture(minimumDistance: 0)
          .onChanged { dragging = min(max($0.location.x / max(width, 1), 0), 1) }
          .onEnded { _ in
            if let dragging { seek(timeline.time(at: dragging)) }
            dragging = nil
          })
    }
    .frame(height: Size.scrubberHeight)
    .accessibilityElement()
    .accessibilityLabel(Text(.loci("player.position")))
    .accessibilityValue(Text(verbatim: MediaTime.text(time)))
  }
}

private struct ScrubberPreview: View {
  let timeline: Timeline
  let share: Double
  let barWidth: CGFloat
  @State private var pillWidth: CGFloat = 64

  var body: some View {
    let target = timeline.time(at: share)
    let chapter = timeline.chapter(at: target)
    let keyPoint = timeline.keyPoint(at: target)
    let x = min(max(barWidth * share - pillWidth / 2, 0), max(barWidth - pillWidth, 0))
    VStack(spacing: 2) {
      if let keyPoint {
        HStack(spacing: 4) {
          Circle().fill(Palette.Marked.fill).frame(width: 5, height: 5)
          Text(verbatim: keyPoint.title)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(Palette.ink)
            .lineLimit(1)
        }
        .frame(maxWidth: 220)
      } else if let chapter {
        Text(verbatim: chapter.title)
          .font(.system(size: 11, weight: .medium))
          .foregroundStyle(Palette.ink)
          .lineLimit(1)
          .frame(maxWidth: 220)
      }
      Text(verbatim: MediaTime.text(target))
        .font(.system(size: 11, weight: .medium))
        .monospacedDigit()
        .foregroundStyle(Palette.inkMuted)
    }
    .padding(.horizontal, 8)
    .padding(.vertical, 5)
    .solidGlass(in: RoundedRectangle(cornerRadius: Radius.row, style: .continuous))
    .shadow(color: .black.opacity(0.16), radius: 10, y: 4)
    .fixedSize()
    .onGeometryChange(for: CGFloat.self, of: \.size.width) { pillWidth = $0 }
    .offset(x: x, y: (keyPoint != nil || chapter != nil) ? -48 : -32)
  }
}

/// A round button with a symbol, as the controls under a player use.
struct RoundIconButton: View {
  let symbol: String
  let title: LocalizedStringResource
  var size: CGFloat = Size.controlButton
  var symbolSize: CGFloat = 17
  /// Shows what it opens is open: a dark glyph on an amber circle.
  var on = false
  /// Secondary control styling: muted ink at rest, brightening on hover.
  var muted = false
  let action: () -> Void
  @State private var hovering = false

  var body: some View {
    Button(action: action) {
      Image(systemName: symbol)
        .font(.system(size: symbolSize, weight: .regular))
        .foregroundStyle(on ? Palette.Marked.onFill : (muted && !hovering ? Palette.inkMuted : Palette.ink))
        .environment(\.locale, Locale(identifier: "en"))
        .frame(width: size, height: size)
        .background(Circle().fill(on ? Palette.Marked.fill : hovering ? Palette.fillStrong : .clear))
        .contentShape(Circle())
    }
    .buttonStyle(PressStyle())
    .onHover { hovering = $0 }
    .help(Text(title))
    .accessibilityLabel(Text(title))
  }
}

/// A quiet capsule that holds a setting, such as the speed or which subtitles show.
struct Chip<Label: View>: View {
  var open = false
  let action: () -> Void
  @ViewBuilder let label: () -> Label
  @State private var hovering = false

  var body: some View {
    Button(action: action) {
      HStack(spacing: 5) { label() }
        .font(.system(size: 12, weight: .medium))
        .foregroundStyle(hovering || open ? Palette.ink : Palette.inkMuted)
        .padding(.horizontal, 10)
        .frame(height: 28)
        .background(Capsule().fill(hovering || open ? Palette.fillStrong : .clear))
        .contentShape(Capsule())
        .fixedSize()
    }
    .buttonStyle(PressStyle())
    .onHover { hovering = $0 }
  }
}

/// The small chevron after a chip's words.
struct ChipChevron: View {
  var body: some View {
    Image(systemName: "chevron.down").font(.system(size: 7, weight: .bold)).opacity(0.6)
  }
}
