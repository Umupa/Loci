import AppIntents
import LociGlance
import LociModel
import SwiftUI
import WidgetKit

/// A home panel on the home screen or the lock screen, the one chosen in its settings.
struct PanelWidget: Widget {
  var body: some WidgetConfiguration {
    AppIntentConfiguration(kind: "panel", intent: PanelChoice.self, provider: PanelTimeline()) { entry in
      PanelWidgetEntryView(entry: entry)
    }
    .configurationDisplayName(LocalizedStringResource("widget.name"))
    .supportedFamilies([
      .systemSmall, .systemMedium, .systemLarge, .accessoryRectangular, .accessoryInline, .accessoryCircular,
    ])
  }
}

struct PanelEntry: TimelineEntry {
  let date: Date
  let panel: GlancePanel?
  /// The home panels after it, for the large size to fill its room with.
  var following: [GlancePanel] = []
}

struct PanelTimeline: AppIntentTimelineProvider {
  func placeholder(in context: Context) -> PanelEntry {
    PanelEntry(date: .now, panel: nil)
  }

  func snapshot(for choice: PanelChoice, in context: Context) async -> PanelEntry {
    entry(for: choice)
  }

  /// The app reloads the widgets whenever it writes a glance; the hourly entry only reads it again.
  func timeline(for choice: PanelChoice, in context: Context) async -> Timeline<PanelEntry> {
    Timeline(entries: [entry(for: choice)], policy: .after(.now.addingTimeInterval(3600)))
  }

  private func entry(for choice: PanelChoice) -> PanelEntry {
    let panels = SharedGlance.current()?.panels ?? []
    let index = panels.firstIndex { $0.id == choice.panel?.id } ?? panels.startIndex
    guard panels.indices.contains(index) else { return PanelEntry(date: .now, panel: nil) }
    return PanelEntry(date: .now, panel: panels[index], following: Array(panels[(index + 1)...]))
  }
}

struct PanelWidgetEntryView: View {
  @Environment(\.widgetFamily) private var family
  let entry: PanelEntry

  var body: some View {
    PanelWidgetView(panel: entry.panel, following: entry.following, family: Self.family(family)) { section, item in
      Button(intent: CheckItem(panel: entry.panel?.id ?? "", section: section, item: item.id)) {
        CheckCircle(done: item.done)
      }
      .buttonStyle(.plain)
      .disabled(item.proposed)
    }
    .containerBackground(Ink.card, for: .widget)
  }

  static func family(_ family: WidgetFamily) -> GlanceFamily {
    switch family {
    case .systemSmall: .small
    case .systemLarge, .systemExtraLarge: .large
    case .accessoryRectangular: .rectangular
    case .accessoryInline: .inline
    case .accessoryCircular: .circular
    default: .medium
    }
  }
}

/// Which panel a widget shows.
struct PanelChoice: WidgetConfigurationIntent {
  static let title = LocalizedStringResource("widget.name")

  @Parameter(title: LocalizedStringResource("widget.panel"))
  var panel: PanelEntity?
}

/// A home panel, as the widget's settings list it.
struct PanelEntity: AppEntity {
  static let typeDisplayRepresentation = TypeDisplayRepresentation(name: LocalizedStringResource("widget.panel"))
  static let defaultQuery = PanelQuery()

  let id: String
  let title: String

  var displayRepresentation: DisplayRepresentation {
    DisplayRepresentation(title: "\(title)")
  }
}

struct PanelQuery: EntityQuery {
  func entities(for identifiers: [String]) async throws -> [PanelEntity] {
    try await suggestedEntities().filter { identifiers.contains($0.id) }
  }

  func suggestedEntities() async throws -> [PanelEntity] {
    (SharedGlance.current()?.panels ?? []).map { PanelEntity(id: $0.id, title: $0.title) }
  }
}
