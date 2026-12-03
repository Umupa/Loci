import LociModel
import SwiftUI

/// What the rows of the panels drawn here read beyond themselves: the home they belong to, the source
/// snapshots their numbers come from, and the person's takes on their list lines.
struct PanelContext: Equatable {
  var home = Home.chat
  var readings = PanelReadings()
  var marks: [String: [PanelLineKey: PanelLineMark]] = [:]

  func number(_ number: PanelNumber) -> Double? { readings.number(number, of: home) }
  func number(_ number: PanelNumber?) -> Double? { number.flatMap { readings.number($0, of: home) } }
  func text(_ text: PanelText?) -> String? { text.flatMap { readings.text($0, of: home) } }
  func value(_ field: SourceField) -> SourceValue? { readings.value(field, of: home) }

  /// The points of a field, oldest first; empty when the source has none yet.
  func points(_ field: SourceField?) -> [SourcePoint] {
    guard let field, case .points(let points) = value(field) else { return [] }
    return points
  }
}

extension EnvironmentValues {
  @Entry var panelContext = PanelContext()
  /// The panel whose rows are drawn here.
  @Entry var panelRef: PanelRef?
  /// How the column names that panel: by name for its own, by `PanelRef.key` for a pinned one.
  @Entry var panelKey = ""
  /// How tall charts are drawn: taller in a panel opened out.
  @Entry var chartHeight: CGFloat = 170
  /// The panels a page starts with opened out.
  @Entry var panelOpening = PanelOpening()
  /// Where this device keeps its own order of the panels; `nil` keeps the Mac's order.
  @Entry var panelOrder: (any PanelOrdering)?
}
