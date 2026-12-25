import LociModel
import SwiftUI

/// An item's cover at a fixed size, so the titles beside a column of them line up; its first letter in the
/// serif until there is a cover.
struct ItemFace: View {
  @Environment(\.host) private var host
  let item: Item
  var size = CGSize(width: 52, height: 62)
  @State private var image: Image?

  private var pixels: Int { CoverThumbnailCache.bucket(for: max(Int(ceil(max(size.width, size.height) * 3)), 96)) }

  private struct LoadKey: Equatable {
    let id: EntityID
    let contentHash: ContentHash?
    let pixels: Int
  }

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
    let exact = CoverThumbnailCache.image(for: item.id, contentHash: item.contentHash, pixels: pixels)
    let shown = exact ?? image ?? CoverThumbnailCache.bestImage(for: item.id, contentHash: item.contentHash)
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
    .task(id: LoadKey(id: item.id, contentHash: item.contentHash, pixels: pixels)) {
      if let cached = CoverThumbnailCache.image(for: item.id, contentHash: item.contentHash, pixels: pixels) {
        image = cached
        return
      }
      if let loaded = await CoverThumbnailCache.load(for: item, pixels: pixels, from: host), !Task.isCancelled {
        image = loaded.image
      }
    }
  }
}
