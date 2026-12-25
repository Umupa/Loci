import LociModel
import LociReaderKit
import SwiftUI

/// A chapter chosen from the list; a new serial chooses it again.
struct ChapterJump: Equatable {
  let chapter: Outline.Chapter
  let serial: Int
}

/// The episode's chapters in a list of their own, the one playing filled in and kept in view, so an episode of
/// hours is crossed without scrolling past them. Only this follows the clock.
struct EpisodeChapters: View {
  let chapters: [Outline.Chapter]
  let player: Player
  let choose: (Outline.Chapter) -> Void
  @Environment(\.reducesMotion) private var reduceMotion

  var body: some View {
    let current = chapters.last { $0.start <= player.time }
    ChapterList(chapters: chapters, current: current, playing: player.playing, choose: choose)
      .equatable()
  }
}

private struct ChapterList: View, Equatable {
  let chapters: [Outline.Chapter]
  let current: Outline.Chapter?
  let playing: Bool
  let choose: (Outline.Chapter) -> Void
  @Environment(\.reducesMotion) private var reduceMotion
  @State private var track = ScrollTrack()
  @State private var position = ScrollPosition(idType: Duration.self)

  nonisolated static func == (left: Self, right: Self) -> Bool {
    left.chapters == right.chapters && left.current == right.current && left.playing == right.playing
  }

  var body: some View {
    ScrollViewReader { proxy in
      ScrollView {
        LazyVStack(spacing: 1) {
          ForEach(chapters, id: \.start) { chapter in
            ChapterRow(chapter: chapter, current: chapter == current) { choose(chapter) }
          }
        }
        .padding(.vertical, Spacing.xs)
      }
      .scrollIndicators(.never)
      .scrollPosition($position)
      .scrollTracked(by: track)
      .mask(FadedEdges())
      .overlay(alignment: .trailing) {
        ScrollRail(track: track, insets: EdgeInsets(top: Spacing.xs, leading: 0, bottom: Spacing.l, trailing: 0)) {
          position.scrollTo(y: $0)
        }
        .offset(x: ScrollRail.width)
      }
      .onAppear { if let current { proxy.scrollTo(current.start, anchor: .center) } }
      .onChange(of: current) { _, current in
        guard playing, let current else { return }
        withAnimation(reduceMotion ? nil : Motion.standard) { proxy.scrollTo(current.start, anchor: .center) }
      }
    }
  }
}

/// The list fading into the page where it is cut off.
private struct FadedEdges: View {
  var body: some View {
    VStack(spacing: 0) {
      LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: Spacing.xs)
      Color.black
      LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: Spacing.l)
    }
  }
}

private struct ChapterRow: View {
  let chapter: Outline.Chapter
  let current: Bool
  let action: () -> Void
  @State private var hovering = false

  var body: some View {
    Button(action: action) {
      HStack(alignment: .firstTextBaseline, spacing: Spacing.xs) {
        Text(verbatim: chapter.title)
          .font(current ? Typography.bodyEmphasis : Typography.body)
          .foregroundStyle(current || hovering ? Palette.ink : Palette.inkMuted)
          .lineLimit(1)
          .truncationMode(.tail)
        Spacer(minLength: 0)
        Text(verbatim: MediaTime.text(chapter.start))
          .font(Typography.figures)
          .foregroundStyle(current ? Palette.Active.text : Palette.inkMuted)
      }
      .padding(.horizontal, 10)
      .frame(height: 30)
      .background(
        RoundedRectangle(cornerRadius: Radius.row, style: .continuous)
          .fill(current ? Palette.fillStrong : hovering ? Palette.fill : .clear)
      )
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .onHover { hovering = $0 }
    .help(Text(verbatim: chapter.title))
    .accessibilityAddTraits(current ? .isSelected : [])
  }
}
