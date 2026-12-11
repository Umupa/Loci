import LociGlance
import LociModel
import SwiftUI

/// An item's cover at a fixed size, so the titles beside a column of them line up; its first letter in the
/// serif until there is a cover.
struct ItemFace: View {
  @Environment(\.host) private var host
  let item: Item
  var size = CGSize(width: 52, height: 62)
  @State private var image: Image?

  private var pixels: Int { max(Int(ceil(max(size.width, size.height) * 3)), 96) }

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
    let shown = image ?? CoverThumbnailCache.image(for: item.id, pixels: pixels)
    Group {
      if let shown {
        shown.resizable().scaledToFill()
      } else {
        Rectangle().fill(Ink.nest).overlay {
          Text(verbatim: item.title.first.map(String.init) ?? "")
            .font(.system(size: size.width * 0.38, weight: .semibold, design: .serif)).foregroundStyle(Ink.inkMuted)
        }
      }
    }
    .frame(width: size.width, height: size.height)
    .clipShape(shape)
    .overlay(shape.strokeBorder(Ink.line, lineWidth: Metrics.hairline))
    .task(id: item.id) {
      if let cached = CoverThumbnailCache.image(for: item.id, pixels: pixels) {
        image = cached
        return
      }
      guard let data = try? await host.run(ReadCover(item: item.id)) ?? nil,
        let decoded = await Picture.thumbnail(data, maxPixels: pixels),
        !Task.isCancelled
      else { return }
      CoverThumbnailCache.store(decoded, for: item.id, pixels: pixels)
      image = decoded
    }
  }
}
