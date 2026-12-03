import LociGlance
import LociModel
import SwiftUI

/// The companion's face in a circle: the picture the person gave it, or Loci's own. At the size of the bar's
/// buttons, the episode playing rings it.
struct CompanionFace: View {
  @Environment(\.host) private var host
  var size: CGFloat = Metrics.chrome
  @State private var avatar: Feed<Avatar?>?

  var body: some View {
    face
      .resizable()
      .scaledToFill()
      .frame(width: size, height: size)
      .clipShape(.circle)
      .overlay(Circle().strokeBorder(Ink.lineStrong, lineWidth: Metrics.hairline))
      .shadow(color: .black.opacity(size >= Metrics.chrome ? 0.3 : 0), radius: 6, y: 4)
      .overlay {
        if size >= Metrics.chrome { ListenRing(diameter: size) }
      }
      .subscribing(LociAvatar(), into: $avatar)
      .accessibilityHidden(true)
  }

  private var face: Image {
    if let data = avatar?.value??.data, let image = Picture.image(data) { return image }
    return Self.drawing ?? Image(systemName: "circle.fill")
  }

  /// Loci's own portrait, composed for a circle.
  @MainActor private static let drawing: Image? = Bundle.module.url(forResource: "loci-face", withExtension: "png")
    .flatMap { try? Data(contentsOf: $0) }
    .flatMap(Picture.image)
}
