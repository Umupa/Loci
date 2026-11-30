import LociModel
import SwiftUI

struct MissingRelayView: View {
  let availability: RemoteAvailability

  var body: some View {
    Text(availability == .missingRelay ? "remote.missingRelay" : "remote.unavailable")
      .foregroundStyle(.secondary)
      .frame(maxWidth: .infinity, maxHeight: .infinity)
  }
}
