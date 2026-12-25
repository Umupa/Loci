import SwiftUI

/// The progress bar of a player: a thin track cut into its chapters, what has played in ink, the key points in amber
/// along it. Under the pointer it thickens, a knob appears, and a pill above tells the time there with the key point or
/// chapter it falls in. While only the key points play, everything but them fades.
struct Scrubber: View {
  let timeline: Timeline
  let time: Duration
  var onlyKeyPoints = false
  let seek: (Duration) -> Void
  @State private var dragging: Double?
  @State private var hovering: Double?
  @Environment(\.reducesMotion) private var reduceMotion

  private var raised: Bool { dragging != nil || hovering != nil }

  var body: some View {
    GeometryReader { frame in
      let width = frame.size.width
      let played = dragging ?? timeline.share(time)
      ScrubberTrack(timeline: timeline, played: played, onlyKeyPoints: onlyKeyPoints, raised: raised)
        .frame(width: width, height: Size.scrubberHeight)
        .overlay(alignment: .leading) {
          Circle()
            .fill(.white)
            .overlay(Circle().strokeBorder(.black.opacity(0.16), lineWidth: Size.hairline))
            .shadow(color: .black.opacity(0.3), radius: 2, y: 1)
            .frame(width: Size.knob, height: Size.knob)
            .scaleEffect(raised ? 1 : 0.2)
            .opacity(raised ? 1 : 0)
            .offset(x: width * played - Size.knob / 2)
        }
        .animation(reduceMotion ? nil : Motion.quick, value: raised)
        .contentShape(Rectangle())
        .overlay(alignment: .topLeading) {
          if let share = dragging ?? hovering, timeline.length > .zero {
            ScrubberPreview(timeline: timeline, share: share, barWidth: width).allowsHitTesting(false)
          }
        }
        .onContinuousHover { phase in
          switch phase {
          case .active(let location): hovering = min(max(location.x / max(width, 1), 0), 1)
          case .ended: hovering = nil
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

/// The track itself: one rounded piece per chapter with a hairline of air between, filled in ink as far as it has
/// played, the key points laid on it in amber.
private struct ScrubberTrack: View {
  let timeline: Timeline
  let played: Double
  let onlyKeyPoints: Bool
  let raised: Bool

  var body: some View {
    Canvas { context, size in
      let thickness: CGFloat = raised ? 5 : 3
      let top = (size.height - thickness) / 2
      let pieces = timeline.pieces.map { piece in
        let start = size.width * piece.lowerBound + (piece.lowerBound > 0 ? Self.gap / 2 : 0)
        let end = size.width * piece.upperBound - (piece.upperBound < 1 ? Self.gap / 2 : 0)
        return Path(
          roundedRect: CGRect(x: start, y: top, width: max(end - start, 1), height: thickness),
          cornerRadius: thickness / 2)
      }
      var track = Path()
      for piece in pieces { track.addPath(piece) }
      context.clip(to: track)
      let band = { (from: Double, to: Double) in
        Path(CGRect(x: size.width * from, y: top, width: max(size.width * (to - from), 2), height: thickness))
      }
      var rest = context
      rest.opacity = onlyKeyPoints ? 0.35 : 1
      rest.fill(band(0, 1), with: .color(Palette.ink.opacity(0.2)))
      rest.fill(band(0, played), with: .color(Palette.ink.opacity(0.85)))
      for span in timeline.keyPoints {
        context.fill(band(span.lowerBound, span.upperBound), with: .color(Palette.Active.fill))
      }
    }
    .animation(Motion.quick, value: raised)
    .accessibilityHidden(true)
  }

  private static let gap: CGFloat = 2
}

private struct ScrubberPreview: View {
  let timeline: Timeline
  let share: Double
  let barWidth: CGFloat
  @State private var pillWidth: CGFloat = 64

  var body: some View {
    let target = timeline.time(at: share)
    let mark = timeline.mark(at: target)
    let x = min(max(barWidth * share - pillWidth / 2, 0), max(barWidth - pillWidth, 0))
    VStack(spacing: 1) {
      if let mark {
        HStack(spacing: 5) {
          if mark.keyPoint { Circle().fill(Palette.Active.fill).frame(width: 5, height: 5) }
          Text(verbatim: mark.title)
            .font(.system(size: 11.5, weight: .semibold))
            .foregroundStyle(Palette.ink)
            .lineLimit(1)
        }
        .frame(maxWidth: 240)
      }
      Text(verbatim: MediaTime.text(target))
        .font(.system(size: 11, weight: .medium).monospacedDigit())
        .foregroundStyle(Palette.inkMuted)
    }
    .padding(.horizontal, 9)
    .padding(.vertical, 5)
    .solidGlass(in: RoundedRectangle(cornerRadius: Radius.row, style: .continuous))
    .shadow(color: .black.opacity(0.18), radius: 10, y: 4)
    .fixedSize()
    .onGeometryChange(for: CGFloat.self, of: \.size.width) { pillWidth = $0 }
    .offset(x: x, y: mark == nil ? -30 : -44)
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
