import Foundation
import LociMobileUI
import LociModel
import SwiftUI

/// Sharing to Loci on made-up data: `share` is the share sheet's card over a page, `share-unpaired` the card on a
/// phone with no Mac, `waiting` the home page with links waiting and one refused, `waiting-list` their list.
enum SampleShare {
  @MainActor @ViewBuilder static func screen(_ scene: String, root: MobileRoot) -> some View {
    switch scene {
    case "share", "share-unpaired": Page().sheet(isPresented: .constant(true)) { card(paired: scene == "share") }
    case "waiting-list": WaitingLinksList().waitingLinks(waiting)
    default: root.waitingLinks(waiting)
    }
  }

  static let input = SharedInput(
    url: URL(string: "https://e2b.dev/blog/firecracker-snapshots")!,
    title: "How we restore Firecracker snapshots in 150 ms")

  static func card(paired: Bool) -> some View {
    ShareCard(input: input, paired: paired) { _ in }
      .presentationDetents([.height(paired ? 300 : 220)])
      .presentationDragIndicator(.visible)
  }

  static let waiting = WaitingLinks(
    mac: "MacBook Pro",
    entries: [
      WaitingLinks.Entry(id: EntityID(), url: input.url, why: "冷启动那段和沙箱调度有关", failure: nil),
      WaitingLinks.Entry(
        id: EntityID(), url: URL(string: "https://www.youtube.com/watch?v=sandbox")!, why: nil, failure: nil),
      WaitingLinks.Entry(
        id: EntityID(), url: URL(string: "https://mp.weixin.qq.com/s/abc")!, why: nil,
        failure: .invalidRequest("cannot read")),
    ])
}

/// A page in a browser, for the share sheet to come up over.
private struct Page: View {
  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      Text(verbatim: "e2b.dev").font(.footnote).foregroundStyle(.secondary).frame(maxWidth: .infinity)
      Text(verbatim: SampleShare.input.title ?? "").font(.system(size: 30, weight: .bold, design: .serif))
      ForEach(0..<8, id: \.self) { _ in
        RoundedRectangle(cornerRadius: 3).fill(.secondary.opacity(0.25)).frame(height: 10)
      }
      Spacer()
    }
    .padding(24)
  }
}
