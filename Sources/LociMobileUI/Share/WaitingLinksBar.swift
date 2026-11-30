import LociGlance
import LociModel
import SwiftUI

/// The line above the composer while shared links wait for a Mac: how many, on the paper so the panels behind do
/// not show through, or in amber how many it would not take. Tapping it lists them.
struct WaitingLinksBar: View {
  @Environment(\.waitingLinks) private var links
  @State private var listing = false

  var body: some View {
    if let summary = links.summary {
      Button {
        listing = true
      } label: {
        HStack(spacing: 8) {
          Image(systemName: summary.isRefusal ? "exclamationmark.circle" : "arrow.up.circle")
          Text(summary.words).lineLimit(1)
        }
        .font(.system(size: 15, weight: .medium))
        .foregroundStyle(summary.isRefusal ? AnyShapeStyle(Ink.onAccent) : AnyShapeStyle(Ink.inkMuted))
        .padding(.horizontal, 18)
        .frame(height: 40)
        .background(summary.isRefusal ? AnyShapeStyle(Ink.accent) : AnyShapeStyle(Ink.paperVeil), in: .capsule)
        .contentShape(.capsule)
      }
      .buttonStyle(.plain)
      .lociGlass(in: .capsule, interactive: true)
      .padding(.bottom, 10)
      .transition(.move(edge: .bottom).combined(with: .opacity))
      .sheet(isPresented: $listing) {
        WaitingLinksList()
          .presentationDetents([.medium, .large])
      }
    }
  }
}

/// Every waiting link: where it is from, the person's sentence, and whether it waits or was refused, with
/// 「再试一次」 for a refused one; swiping one away removes it. The sheet the line above the composer opens.
public struct WaitingLinksList: View {
  @Environment(\.waitingLinks) private var links

  public init() {}

  public var body: some View {
    List(links.entries) { entry in
      HStack(alignment: .top, spacing: 12) {
        SiteBadge(site: entry.url.host() ?? entry.url.absoluteString, size: 30)
        VStack(alignment: .leading, spacing: 3) {
          Text(verbatim: entry.url.host() ?? entry.url.absoluteString)
            .font(Typeface.line).foregroundStyle(Ink.ink).lineLimit(1)
          Text(verbatim: entry.url.path()).font(Typeface.small).foregroundStyle(Ink.inkMuted).lineLimit(1)
          if let why = entry.why {
            Text(verbatim: why).font(Typeface.small).foregroundStyle(Ink.ink).lineLimit(2)
          }
          state(entry)
        }
        Spacer(minLength: 0)
        if entry.failure != nil {
          Button(.share("share.retry")) { links.retry(entry.id) }
            .font(Typeface.label).foregroundStyle(Ink.accentInk).buttonStyle(.plain)
        }
      }
      .padding(.vertical, 6)
      .listRowBackground(Color.clear)
      .swipeActions {
        Button(.share("share.remove"), role: .destructive) { links.remove(entry.id) }
      }
    }
    .listStyle(.plain)
    .scrollContentBackground(.hidden)
    .background(Backdrop())
  }

  @ViewBuilder private func state(_ entry: WaitingLinks.Entry) -> some View {
    if let failure = entry.failure {
      Text(WaitingLinks.Entry.reason(for: failure)).font(Typeface.small).foregroundStyle(Ink.accentInk)
    } else {
      Text(.share("share.waitingState")).font(Typeface.small).foregroundStyle(Ink.inkFaint)
    }
  }
}

extension WaitingLinks.Summary {
  var isRefusal: Bool {
    if case .refused = self { return true }
    return false
  }

  var words: LocalizedStringResource {
    switch self {
    case .waiting(let count, let mac): .share("share.waiting \(count) \(mac)")
    case .refused(let count): .share("share.refused \(count)")
    }
  }
}
