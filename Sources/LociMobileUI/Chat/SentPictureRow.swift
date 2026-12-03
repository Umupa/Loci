import LociGlance
import LociModel
import SwiftUI

/// The pictures the person sent with a message, on the right above it: one as it is, more as squares side by
/// side, three to a row.
struct SentPictureRow: View {
  let pictures: [ChatPicture]
  let conversation: ConversationRef

  var body: some View {
    if pictures.count == 1, let picture = pictures.first {
      let ratio = CGFloat(picture.width) / CGFloat(max(picture.height, 1))
      let width = min(240, 220 * ratio)
      SentPictureTile(picture: picture, conversation: conversation)
        .frame(width: width, height: width / ratio)
        .clipShape(.rect(cornerRadius: 16, style: .continuous))
    } else {
      LazyVGrid(columns: Array(repeating: GridItem(.fixed(92), spacing: 4), count: min(pictures.count, 3)), spacing: 4)
      {
        ForEach(pictures) { picture in
          SentPictureTile(picture: picture, conversation: conversation)
            .frame(width: 92, height: 92)
            .clipShape(.rect(cornerRadius: 10, style: .continuous))
        }
      }
      .fixedSize()
    }
  }
}

private struct SentPictureTile: View {
  let picture: ChatPicture
  let conversation: ConversationRef
  @Environment(\.host) private var host
  @State private var image: Image?

  var body: some View {
    ZStack {
      Rectangle().fill(Ink.fill)
      if let image { image.resizable().aspectRatio(contentMode: .fill) }
    }
    .task(id: picture.id) {
      guard let data = try? await host.run(ReadChatPicture(in: conversation, named: picture.name)) else { return }
      image = Picture.image(data)
    }
  }
}
