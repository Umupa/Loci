import LociModel
import LociReaderKit
import SwiftUI

/// A podcast episode as a player shows it: what it is and its chapters on one side, what is being said on the
/// other, each scrolling on its own; its controls are in the play bar. In a narrow window the chapters and the
/// transcript take turns under the head.
struct EpisodePage: View {
  @Environment(\.host) private var host
  @Environment(\.showFailure) private var showFailure
  @Environment(\.changesAllowed) private var changesAllowed
  let model: EpisodeModel
  @Binding var follow: TranscriptFollow
  @Binding var chosen: ClosedRange<Int>?
  @Binding var searching: Bool
  /// Room the page leaves at the right of its top bar for the button that brings the panel back.
  var trailingRoom: CGFloat = 0
  @State private var jump: ChapterJump?
  @State private var tab = Tab.transcript
  @State private var width: CGFloat = 0

  enum Tab: Hashable { case chapters, transcript }

  /// The least room both columns are readable in.
  static let twoColumns: CGFloat = 720

  var body: some View {
    ZStack(alignment: .topLeading) {
      Color.clear
      if width >= Self.twoColumns {
        HStack(alignment: .top, spacing: 0) {
          VStack(alignment: .leading, spacing: Spacing.s) {
            EpisodeHead(model: model, compact: false)
              .padding(.horizontal, 10)
            chapters
          }
          .frame(width: Size.episodeSide)
          .padding(.top, Size.pageBar)
          .padding(.leading, 14)
          transcript(top: Size.pageBar).underTopBar()
        }
      } else if width > 0 {
        VStack(spacing: Spacing.s) {
          EpisodeHead(model: model, compact: true)
            .padding(.top, Size.pageBar)
            .padding(.horizontal, Spacing.l)
          if tab == .chapters, !model.chapters.isEmpty {
            chapters.padding(.horizontal, 14)
          } else {
            transcript(top: Spacing.s)
          }
        }
      }
    }
    .overlay(alignment: .top) {
      if width > 0, width < Self.twoColumns, !model.chapters.isEmpty {
        HStack(spacing: 2) {
          FilterChip(title: .loci("episode.chapters"), chosen: tab == .chapters) { tab = .chapters }
          FilterChip(title: .loci("episode.transcript"), chosen: tab == .transcript) { tab = .transcript }
        }
        .padding(.top, Size.topBarTop)
      }
    }
    .overlay(alignment: .topTrailing) {
      EpisodeBarControls(model: model, translate: translate)
        .topCorner()
        .padding(.trailing, trailingRoom)
    }
    .onGeometryChange(for: CGFloat.self, of: \.size.width) { width = $0 }
  }

  private var chapters: some View {
    EpisodeChapters(chapters: model.chapters, player: model.player) { chapter in
      model.play(chapter.start)
      jump = ChapterJump(chapter: chapter, serial: (jump?.serial ?? 0) + 1)
    }
  }

  private func transcript(top: CGFloat) -> some View {
    EpisodeTranscript(model: model, follow: $follow, chosen: $chosen, searching: $searching, jump: jump, top: top)
  }

  private func translate() {
    guard changesAllowed else { return }
    model.mode.wrappedValue = .both
    Task {
      do throws(HostError) {
        _ = try await host.run(TranslateTranscript(item: model.item.id))
      } catch {
        showFailure(error)
      }
    }
  }
}
