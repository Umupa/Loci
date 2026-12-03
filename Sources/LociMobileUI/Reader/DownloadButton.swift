import LociGlance
import LociModel
import SwiftUI

/// Keeps an item on this device, shows it being fetched, or lets it go.
struct DownloadButton: View {
  @Environment(\.downloads) private var downloads
  @Environment(\.mac) private var mac
  let item: Item

  var body: some View {
    switch downloads?.state(of: item.id) {
    case .kept:
      GlassCircleButton(symbol: "arrow.down.circle.fill", label: .mobile("library.removeDownload")) {
        downloads?.remove(item)
      }
    case .fetching:
      DownloadMark(state: downloads?.state(of: item.id))
        .frame(width: Metrics.chrome, height: Metrics.chrome)
        .lociGlass(in: .circle)
    default:
      GlassCircleButton(symbol: "arrow.down.circle", label: .mobile("library.download")) { downloads?.keep(item) }
        .disabled(mac?.isOffline == true || downloads == nil)
    }
  }
}
