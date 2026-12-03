import LociGlance
import SwiftUI

/// What stands where the composer would be while the Mac cannot take changes. A Mac only to be reached on this
/// network, and not on it, says so after a broken route.
struct OfflineBar: View {
  let mac: MacState

  var body: some View {
    HStack(spacing: 10) {
      if mac.away { RouteMark(route: nil) }
      Text(mac.away ? .mobile("mac.away \(mac.machine.name)") : .mobile("mac.offline \(mac.machine.name)"))
        .lineLimit(1)
    }
    .font(Typeface.body)
    .foregroundStyle(Ink.inkMuted)
    .frame(maxWidth: .infinity)
    .frame(height: Metrics.composer)
    .lociGlass(in: .capsule)
  }
}
