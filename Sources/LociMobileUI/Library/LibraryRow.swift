import LociGlance
import LociModel
import SwiftUI

/// One item of the library: its cover, its title, where it is from, how long a podcast is, and whether it is
/// kept on this device. Holding it offers to keep it here or let it go, and to mark it read.
struct LibraryRow: View {
  @Environment(\.host) private var host
  @Environment(\.downloads) private var downloads
  @Environment(\.mac) private var mac
  @Environment(\.locale) private var locale
  let item: Item
  let open: () -> Void

  var body: some View {
    Button(action: open) {
      HStack(spacing: 14) {
        ItemFace(item: item)
        VStack(alignment: .leading, spacing: 4) {
          Text(verbatim: item.title).font(.system(size: 16, weight: .semibold)).foregroundStyle(Ink.ink).lineLimit(2)
          Text(verbatim: byline).font(Typeface.small).foregroundStyle(Ink.inkMuted).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        DownloadMark(state: downloads?.state(of: item.id))
      }
      .padding(.vertical, 10)
      .shelfRow(divided: 52 + 14)
    }
    .buttonStyle(RowPressStyle())
    .pointerLift()
    .contextMenu {
      if downloads?.state(of: item.id) == .kept {
        Button(.mobile("library.removeDownload"), systemImage: "trash") { downloads?.remove(item) }
      } else {
        Button(.mobile("library.download"), systemImage: "arrow.down.circle") { downloads?.keep(item) }
          .disabled(mac?.isOffline == true)
      }
      Button(.mobile("library.markRead"), systemImage: "checkmark.circle") {
        Task { _ = try? await host.run(MarkRead(content: .item(item.id))) }
      }
      .disabled(mac?.isOffline == true)
    }
  }

  /// Where it is from: the site, otherwise its authors; with a podcast's length.
  private var byline: String {
    let from = item.site ?? item.authors.joined(separator: ", ")
    guard case .audio(let duration?) = item.kind else { return from }
    let length = duration.formatted(.units(allowed: [.hours, .minutes], width: .abbreviated).locale(locale))
    return from.isEmpty ? length : "\(from) · \(length)"
  }
}

/// A row straight on the paper: a hairline under it from where its words begin, and a soft wash while it is
/// pressed.
struct RowPressStyle: ButtonStyle {
  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .background {
        RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Ink.fill)
          .padding(.horizontal, -8)
          .opacity(configuration.isPressed ? 1 : 0)
      }
      .animation(.easeOut(duration: configuration.isPressed ? 0.05 : 0.25), value: configuration.isPressed)
  }
}

extension View {
  /// A row of a list on the paper, with a hairline under it starting `divided` in from its leading edge.
  func shelfRow(divided: CGFloat) -> some View {
    padding(.horizontal, 4)
      .overlay(alignment: .bottom) {
        Rectangle().fill(Ink.line).frame(height: Metrics.hairline).padding(.leading, divided + 4)
      }
      .contentShape(.rect)
  }
}

/// Whether an item is on this device: a ring filling while it is fetched, a tick once kept, nothing otherwise.
struct DownloadMark: View {
  let state: Downloads.State?

  var body: some View {
    switch state {
    case .fetching(let share):
      Circle().stroke(Ink.fillStrong, lineWidth: 2.5)
        .overlay { Circle().trim(from: 0, to: share).stroke(Ink.accent, lineWidth: 2.5).rotationEffect(.degrees(-90)) }
        .frame(width: 20, height: 20)
        .accessibilityLabel(Text(.mobile("library.downloading")))
    case .kept:
      Image(systemName: "arrow.down.circle.fill").font(.system(size: 18)).foregroundStyle(Ink.accent)
        .accessibilityLabel(Text(.mobile("library.kept")))
    case .failed:
      Image(systemName: "exclamationmark.circle").font(.system(size: 18)).foregroundStyle(Ink.inkFaint)
        .accessibilityLabel(Text(.mobile("library.downloadFailed")))
    case nil:
      EmptyView()
    }
  }
}
