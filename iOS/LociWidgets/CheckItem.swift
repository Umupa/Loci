import AppIntents
import LociClient
import LociGlance
import LociModel
import WidgetKit

/// Ticks or unticks an item from a widget. The widget shows it at once; the tick waits in the shared folder until
/// the app next reaches the Mac and sends it.
struct CheckItem: AppIntent {
  static let title = LocalizedStringResource("widget.check")
  static let isDiscoverable = false

  @Parameter(title: "Panel") var panel: String
  @Parameter(title: "Section") var section: String
  @Parameter(title: "Item") var item: String

  init() {}

  init(panel: String, section: String, item: String) {
    self.panel = panel
    self.section = section
    self.item = item
  }

  func perform() async throws -> some IntentResult {
    guard let folder = SharedGlance.folder, let glance = SharedGlance.current(),
      let shown = glance.panels.first(where: { $0.id == panel }),
      let (_, items) = PanelFace.firstItems(shown), var ticked = items.first(where: { $0.id == item })
    else { return .result() }
    ticked.done.toggle()
    try folder.queue(PanelTick(machine: glance.mac.id, panel: shown.ref, section: section, item: ticked))
    return .result()
  }
}
