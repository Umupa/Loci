import LociGlance
import LociModel
import LociReaderKit
import SwiftUI

/// A document the companion wrote, as a card in the conversation: its title in the serif and the start of it,
/// set as it will read, fading out. Tapping it grows the whole document out of the card.
struct DocumentCard: View {
  @Environment(\.documents) private var documents
  /// Names the card, so the document opens from where it is and closes back into it.
  let id: AnyHashable
  let document: LociDocument

  static let width: CGFloat = 300

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
    let open = documents?.shown == id
    Button {
      documents?.open(id, document)
    } label: {
      VStack(alignment: .leading, spacing: 10) {
        if let title = document.title {
          Text(verbatim: title).font(.system(size: 19, weight: .semibold, design: .serif)).foregroundStyle(Ink.ink)
            .lineLimit(2)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
        }
        preview
      }
      .padding([.horizontal, .top], 14)
      .padding(.bottom, 6)
      .frame(width: Self.width, alignment: .leading)
      .cardFace(corner: 22)
      .contentShape(shape)
    }
    .buttonStyle(.plain)
    .opacity(documents?.hidden == id ? 0 : 1)
    .background {
      if !open, let documents { shape.fill(.clear).matchedGeometryEffect(id: id, in: documents.space) }
    }
  }

  private var preview: some View {
    ReplyWords(markdown: Self.opening(of: document.body), size: 13)
      .padding([.horizontal, .top], 11)
      .frame(height: 92, alignment: .top)
      .frame(maxWidth: .infinity, alignment: .topLeading)
      .clipped()
      .allowsHitTesting(false)
      .accessibilityHidden(true)
      .nestFace(corner: 14)
      .mask {
        LinearGradient(
          stops: [.init(color: .black, location: 0.5), .init(color: .clear, location: 1)], startPoint: .top,
          endPoint: .bottom)
      }
  }

  /// As much of the start of a document as the preview can show, so a long one is not laid out whole.
  static func opening(of body: String) -> String {
    var taken = 0
    let lines: [Substring] = body.split(separator: "\n", omittingEmptySubsequences: false)
    let shown = lines.prefix(while: { line in
      taken += line.count + 1
      return taken <= 600
    })
    return shown.joined(separator: "\n")
  }
}

/// A link on a line of its own in a reply: the page's site and title, read through the host; tapping it opens
/// the page.
struct LinkCard: View {
  @Environment(\.host) private var host
  @Environment(\.openURL) private var openURL
  let url: URL
  @State private var preview: LinkPreview?

  var body: some View {
    Button {
      openURL(url)
    } label: {
      HStack(spacing: 12) {
        SiteBadge(site: url.host() ?? url.absoluteString, size: 32)
        VStack(alignment: .leading, spacing: 3) {
          Text(verbatim: preview?.site ?? url.host() ?? "").font(.system(size: 13)).foregroundStyle(Ink.inkMuted)
          Text(verbatim: preview?.title ?? url.absoluteString).font(.system(size: 15, weight: .medium))
            .foregroundStyle(Ink.ink).lineLimit(2).multilineTextAlignment(.leading)
        }
        Spacer(minLength: 0)
        Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Ink.inkFaint)
      }
      .padding(.horizontal, 15)
      .padding(.vertical, 13)
      .frame(width: 300, alignment: .leading)
      .cardFace(corner: 22)
    }
    .buttonStyle(.plain)
    .task(id: url) { preview = try? await host.run(ReadLinkPreview(url: url)) }
  }
}
