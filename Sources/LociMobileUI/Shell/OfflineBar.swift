import LociGlance
import SwiftUI

/// What stands where the composer would be while the Mac cannot take changes.
struct OfflineBar: View {
  let name: String

  var body: some View {
    Text(.mobile("mac.offline \(name)"))
      .font(Typeface.body)
      .foregroundStyle(Ink.inkMuted)
      .lineLimit(1)
      .frame(maxWidth: .infinity)
      .frame(height: Metrics.composer)
      .lociGlass(in: .capsule)
  }
}
