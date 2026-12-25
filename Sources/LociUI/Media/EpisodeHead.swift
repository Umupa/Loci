import LociModel
import LociReaderKit
import SwiftUI

/// What an episode's page shows and what it can do.
struct EpisodeModel {
  let item: Item
  let player: Player
  /// The play bar has this episode, and its controls.
  let inBar: Bool
  let length: Duration
  let onlyKeyPoints: Binding<Bool>?
  let transcript: ReadableTranscript?
  let chapters: [Outline.Chapter]
  let notes: [Note]
  let mode: Binding<SubtitleMode>
  let state: EpisodeState
  let actions: (ReadableTranscript) -> PassageActions
  let toggle: () -> Void
  let play: (Duration) -> Void
  let fix: (JobLine.Fix) -> Void
  let pauseJob: () -> Void
  let resumeJob: () -> Void
  let cancelJob: () -> Void
}

/// The top of an episode's page: its cover, show, title and length, and the button that plays it. Beside the
/// transcript it stands in a column; over it, in a narrow window, it lies in a row. What changes how the transcript
/// reads is in the top bar, in `EpisodeBarControls`.
struct EpisodeHead: View {
  let model: EpisodeModel
  let compact: Bool

  var body: some View {
    if compact {
      HStack(alignment: .center, spacing: Spacing.m) {
        cover(Size.episodeCoverSmall)
        VStack(alignment: .leading, spacing: 3) {
          words(lines: 2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        actions
      }
    } else {
      VStack(alignment: .leading, spacing: 0) {
        cover(Size.episodeCover)
        VStack(alignment: .leading, spacing: 5) { words(lines: 5) }.padding(.top, Spacing.m)
        actions.padding(.top, 14)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
  }

  private func cover(_ side: CGFloat) -> some View {
    SquareCover(item: model.item, corner: Radius.cover, edge: side)
      .frame(width: side, height: side)
      .overlay(
        RoundedRectangle(cornerRadius: Radius.cover, style: .continuous)
          .strokeBorder(Palette.lineStrong, lineWidth: Size.hairline))
  }

  @ViewBuilder private func words(lines: Int) -> some View {
    Text(serif: model.item.title, Typography.episodeTitle)
      .foregroundStyle(Palette.ink)
      .lineLimit(lines)
      .lineSpacing(2)
      .fixedSize(horizontal: false, vertical: true)
      .help(Text(verbatim: model.item.title))
    HStack(spacing: 6) {
      if let show = model.item.site ?? model.item.authors.first { SourceName(item: model.item, name: show) }
      Text(verbatim: facts)
    }
    .font(Typography.figures)
    .foregroundStyle(Palette.inkMuted)
    .lineLimit(1)
  }

  @ViewBuilder private var actions: some View {
    if !model.inBar { EpisodePlay(player: model.player, toggle: model.toggle) }
  }

  /// The day it came out and how long it runs.
  private var facts: String {
    var parts: [String] = []
    if let published = model.item.published {
      parts.append(published.date.formatted(date: .abbreviated, time: .omitted))
    }
    if model.length > .zero {
      parts.append(model.length.formatted(.units(allowed: [.hours, .minutes], width: .narrow)))
    }
    return parts.joined(separator: " · ")
  }
}

/// Starts the episode; once it has started, the play bar has its controls.
private struct EpisodePlay: View {
  let player: Player
  let toggle: () -> Void

  var body: some View {
    Button(action: toggle) {
      HStack(spacing: 6) {
        Image(systemName: player.playing ? Symbols.pause : Symbols.play)
          .font(.system(size: 11, weight: .bold))
          .contentTransition(.symbolEffect(.replace))
        Text(player.playing ? .loci("player.pause") : .loci("player.play"))
      }
    }
    .buttonStyle(AmberButtonStyle())
    .disabled(!player.canPlay)
    .fixedSize()
  }
}

/// What changes how an episode's transcript reads, in the page's top bar: only the key points, and its language.
struct EpisodeBarControls: View {
  let model: EpisodeModel
  let translate: () -> Void

  var body: some View {
    HStack(spacing: Spacing.xxs) {
      if let onlyKeyPoints = model.onlyKeyPoints { OnlyKeyPointsButton(on: onlyKeyPoints) }
      switch model.state.language {
      case .none: EmptyView()
      case .offer:
        BarButton(symbol: Symbols.translate, title: .loci("article.translate"), action: translate).changesData()
      case .translating, .paused, .failed, .translated:
        EpisodeLanguageControl(
          language: model.state.language, mode: model.mode, translate: translate, pauseTranslation: model.pauseJob,
          resumeTranslation: model.resumeJob, cancelTranslation: model.cancelJob)
      }
    }
    .fixedSize()
  }
}
