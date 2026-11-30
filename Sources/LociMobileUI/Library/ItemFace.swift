import LociGlance
import LociModel
import SwiftUI

/// An item's cover at a fixed size, so the titles beside a column of them line up; its first letter in the
/// serif until there is a cover.
struct ItemFace: View {
  let item: Item
  var size = CGSize(width: 52, height: 62)
  @State private var cover: Feed<Data?>?

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
    Group {
      if let data = cover?.value ?? nil, let image = Picture.image(data) {
        image.resizable().scaledToFill()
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
    .subscribing(ItemCover(item: item.id), into: $cover)
  }
}
