import LociGlance
import LociModel
import SwiftUI
import Textual

/// A document the companion wrote, as a card in the conversation: its title in the serif and the start of it
/// fading out. Tapping it opens the whole document in a sheet.
struct DocumentCard: View {
  let document: ReplyDocument
  @State private var open = false

  var body: some View {
    Button {
      open = true
    } label: {
      VStack(alignment: .leading, spacing: 10) {
        if let title = document.title {
          Text(verbatim: title).font(.system(size: 20, weight: .semibold, design: .serif)).foregroundStyle(Ink.ink)
            .lineLimit(2)
            .multilineTextAlignment(.leading)
        }
        Text(verbatim: document.body).font(.system(size: 15)).foregroundStyle(Ink.inkMuted)
          .lineLimit(4)
          .multilineTextAlignment(.leading)
          .mask(LinearGradient(colors: [.black, .black, .clear], startPoint: .top, endPoint: .bottom))
      }
      .padding(16)
      .frame(width: 300, alignment: .leading)
      .cardFace(corner: 22)
    }
    .buttonStyle(.plain)
    .sheet(isPresented: $open) {
      ScrollView {
        VStack(alignment: .leading, spacing: 16) {
          if let title = document.title {
            Text(verbatim: title).font(.system(size: 28, weight: .bold, design: .serif)).foregroundStyle(Ink.ink)
          }
          StructuredText(markdown: document.body)
            .font(.system(size: 17)).foregroundStyle(Ink.ink)
            .textual.structuredTextStyle(.default)
            .textual.textSelection(.enabled)
        }
        .padding(24)
      }
      .background(Ink.paper)
      .presentationDragIndicator(.visible)
    }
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
