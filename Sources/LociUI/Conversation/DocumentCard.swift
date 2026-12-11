import LociReaderKit
import SwiftUI

/// A document Loci wrote, as a card in the conversation: its title in the serif, and the start of it in a
/// well that fades out. Clicking it opens the whole document over the conversation.
struct DocumentCard: View {
  @Environment(\.documents) private var documents
  /// Names the card, so the document opens from where it is and closes back into it.
  let id: AnyHashable
  let document: LociDocument

  static let width: CGFloat = 424
  static let corner: CGFloat = 24

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: Self.corner, style: .continuous)
    let open = documents?.shown == id
    let hidden = documents?.hidden == id
    Button {
      documents?.open(id, document)
    } label: {
      VStack(alignment: .leading, spacing: 12) {
        if let title = document.title {
          Text(Serif.attributed(title, Serif.Face(size: 22, weight: .semibold)))
            .foregroundStyle(Palette.ink)
            .lineLimit(2)
            .fixedSize(horizontal: false, vertical: true)
        }
        preview
      }
      .padding([.horizontal, .top], 16)
      .padding(.bottom, 8)
      .frame(width: Self.width, alignment: .leading)
      .background(Palette.bubble, in: shape)
      .overlay(shape.strokeBorder(Palette.bubbleEdge, lineWidth: Size.hairline))
      .contentShape(shape)
    }
    .buttonStyle(PressStyle())
    .opacity(hidden ? 0 : 1)
    .background {
      if !open, let documents { shape.fill(.clear).matchedGeometryEffect(id: id, in: documents.space) }
    }
    .padding(.vertical, 6)
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  private var preview: some View {
    RichText(markdown: Self.excerpt(of: document.body), font: .system(size: 12))
      .environment(\.showsCopyButtons, false)
      .padding([.horizontal, .top], 12)
      .frame(height: 118, alignment: .top)
      .frame(maxWidth: .infinity, alignment: .topLeading)
      .clipped()
      .allowsHitTesting(false)
      .background(Palette.fill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
      .mask {
        LinearGradient(
          stops: [.init(color: .black, location: 0.55), .init(color: .clear, location: 1)], startPoint: .top,
          endPoint: .bottom)
      }
  }

  /// Keeps only the opening lines that can fit in the clipped card preview, closing any open code fence.
  private static func excerpt(of body: String) -> String {
    guard body.count > 900 else { return body }
    var lines: [Substring] = []
    var chars = 0
    var openFence: Substring?
    for line in body.split(separator: "\n", omittingEmptySubsequences: false) {
      lines.append(line)
      chars += line.count + 1
      let trimmed = line.drop(while: \.isWhitespace)
      if let fence = openFence {
        if trimmed.hasPrefix(fence) { openFence = nil }
      } else if trimmed.hasPrefix("```") {
        openFence = "```"
      } else if trimmed.hasPrefix("~~~") {
        openFence = "~~~"
      }
      if lines.count >= 16 || chars >= 900 { break }
    }
    if let openFence { lines.append(openFence) }
    return lines.joined(separator: "\n")
  }
}
