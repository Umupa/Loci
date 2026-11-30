import LociClient
import LociGlance
import LociModel
import SwiftUI
import WidgetKit

@main
struct LociWidgets: WidgetBundle {
  var body: some Widget {
    PanelWidget()
    DeadlineActivityWidget()
    ReplyActivityWidget()
  }
}

/// What the app last wrote for the widgets, with the ticks still waiting shown as made.
enum SharedGlance {
  static var folder: MachineFolder? { MachineFolder.shared(group: SharedGroup.id) }

  static func current() -> Glance? {
    guard let folder, let data = folder.glance(), let glance = try? Glance.decoded(from: data) else { return nil }
    let ticked = Dictionary(grouping: folder.ticks().filter { $0.machine == glance.mac.id }, by: \.panel)
      .mapValues { $0.map(\.item) }
    return glance.applying(ticked)
  }
}
