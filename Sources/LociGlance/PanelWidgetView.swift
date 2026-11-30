import LociModel
import SwiftUI

/// The sizes a panel widget comes in.
public enum GlanceFamily: Hashable, Sendable, CaseIterable {
  case small, medium, large
  /// Lock screen.
  case rectangular, inline, circular
}

/// A panel as a widget: the home-screen sizes on the phone's card colour, the lock-screen ones in whatever the
/// system tints them. `check` makes the circle that ticks an item; the widget passes its intent's button.
public struct PanelWidgetView<Check: View>: View {
  let panel: GlancePanel?
  let family: GlanceFamily
  let check: (String, PanelItem) -> Check

  public init(panel: GlancePanel?, family: GlanceFamily, check: @escaping (String, PanelItem) -> Check) {
    self.panel = panel
    self.family = family
    self.check = check
  }

  public var body: some View {
    if let panel {
      switch family {
      case .small, .medium, .large: HomeFace(panel: panel, family: family, check: check)
      case .rectangular: RectangularFace(panel: panel)
      case .inline: Text("\(panel.title) · \(PanelFace.summary(panel))")
      case .circular: CircularFace(face: PanelFace.circular(panel))
      }
    } else {
      Image(systemName: "rectangle.stack").font(.title2).foregroundStyle(GlanceInk.inkFaint)
    }
  }
}

private struct HomeFace<Check: View>: View {
  let panel: GlancePanel
  let family: GlanceFamily
  let check: (String, PanelItem) -> Check

  var body: some View {
    VStack(alignment: .leading, spacing: family == .small ? 6 : 8) {
      Header(panel: panel)
      if family == .small {
        small
      } else {
        sentence.lineLimit(family == .large ? 4 : 2)
        lines(room: family == .large ? 7 : 3)
      }
      Spacer(minLength: 0)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
  }

  private var sentence: some View {
    Text(LocalizedStringKey(PanelFace.sentenceMarkdown(panel)))
      .font(.system(size: 15, weight: .medium))
      .foregroundStyle(GlanceInk.ink)
  }

  @ViewBuilder private var small: some View {
    switch PanelFace.small(panel) {
    case .items(let section, let items):
      ForEach(items) { item in ItemLine(item: item, check: check(section, item)) }
    case .prominent(let title, let subtitle):
      Text(title).font(.system(size: 22, weight: .semibold)).foregroundStyle(GlanceInk.ink).lineLimit(3)
      if let subtitle { Text(subtitle).font(.system(size: 13)).foregroundStyle(GlanceInk.inkMuted).lineLimit(2) }
    case .cell(let cell):
      Text(cell.value).font(.system(size: 30, weight: .semibold).monospacedDigit()).foregroundStyle(GlanceInk.ink)
      Text(cell.label).font(.system(size: 13)).foregroundStyle(GlanceInk.inkMuted)
    default:
      sentence.lineLimit(5)
    }
  }

  @ViewBuilder private func lines(room: Int) -> some View {
    if let (section, items) = PanelFace.firstItems(panel) {
      ForEach(items.prefix(room)) { item in ItemLine(item: item, check: check(section, item)) }
    } else {
      ForEach(Array(PanelFace.lines(panel, room: room).enumerated()), id: \.offset) { _, line in
        Text(line).font(.system(size: 14)).foregroundStyle(GlanceInk.ink).lineLimit(1)
        Rectangle().fill(GlanceInk.line).frame(height: 0.5)
      }
    }
  }
}

private struct Header: View {
  let panel: GlancePanel

  var body: some View {
    HStack(spacing: 6) {
      if let source = panel.source {
        Text(source.prefix(1).uppercased())
          .font(.system(size: 10, weight: .bold))
          .foregroundStyle(GlanceInk.inkMuted)
          .frame(width: 16, height: 16)
          .background(GlanceInk.line, in: .rect(cornerRadius: 4, style: .continuous))
      }
      Text(panel.title).font(.system(size: 13, weight: .semibold)).foregroundStyle(GlanceInk.inkMuted).lineLimit(1)
    }
  }
}

private struct ItemLine<Check: View>: View {
  let item: PanelItem
  let check: Check

  var body: some View {
    HStack(alignment: .firstTextBaseline, spacing: 8) {
      check
      Text(item.text)
        .font(.system(size: 14))
        .strikethrough(item.done)
        .foregroundStyle(item.done ? AnyShapeStyle(GlanceInk.inkFaint) : AnyShapeStyle(GlanceInk.ink))
        .lineLimit(1)
    }
  }
}

/// The circle an item is ticked with: amber and ticked when done, a faint ring otherwise.
public struct CheckCircle: View {
  let done: Bool

  public init(done: Bool) {
    self.done = done
  }

  public var body: some View {
    ZStack {
      Circle().strokeBorder(done ? AnyShapeStyle(GlanceInk.accent) : AnyShapeStyle(GlanceInk.inkFaint), lineWidth: 1.5)
      if done {
        Circle().fill(GlanceInk.accent)
        Image(systemName: "checkmark").font(.system(size: 9, weight: .bold)).foregroundStyle(GlanceInk.onAccent)
      }
    }
    .frame(width: 18, height: 18)
  }
}

private struct RectangularFace: View {
  let panel: GlancePanel

  var body: some View {
    VStack(alignment: .leading, spacing: 2) {
      Text(panel.title).font(.system(size: 12, weight: .semibold)).opacity(0.7).lineLimit(1)
      Text(PanelFace.summary(panel)).font(.system(size: 14, weight: .semibold)).lineLimit(2)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }
}

private struct CircularFace: View {
  let face: PanelFace

  var body: some View {
    switch face {
    case .ring(let done, let total):
      Gauge(value: Double(done), in: 0...Double(max(total, 1))) {
        EmptyView()
      } currentValueLabel: {
        Text("\(done)/\(total)").font(.system(size: 17, weight: .semibold).monospacedDigit())
      }
      .gaugeStyle(.accessoryCircularCapacity)
    case .value(let value, let label):
      VStack(spacing: 0) {
        Text(value).font(.system(size: 19, weight: .semibold).monospacedDigit()).minimumScaleFactor(0.5)
        Text(label).font(.system(size: 10, weight: .semibold)).opacity(0.7)
      }
    default:
      if case .initial(let letter) = face { Text(letter).font(.system(size: 24, weight: .semibold)) }
    }
  }
}
