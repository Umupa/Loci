import AppKit
import LociModel
import SwiftUI

/// How a follow page filters its episodes.
enum FollowEntryFilter: Hashable {
  case all, unsaved, fresh
}

/// A follow's episodes, newest first: a channel's with their pictures, a show's as date, title and length. What
/// came since `seenBefore` has an amber dot and a fading amber line under it.
struct FollowEntries: View {
  let page: FollowPage
  let seenBefore: Timestamp
  var filter: FollowEntryFilter = .all
  @State private var shown = false

  var body: some View {
    let entries = shownEntries
    let fresh = entries.prefix { $0.isNew(since: seenBefore) }.count
    if entries.isEmpty, filter != .all {
      Text(page.follow.source.kind == .article ? .loci("follow.filterEmptyArticles") : .loci("follow.filterEmpty"))
        .font(Typography.body)
        .foregroundStyle(Palette.inkMuted)
        .padding(.vertical, Spacing.l)
    } else {
      LazyVStack(alignment: .leading, spacing: page.follow.source.isChannel ? Spacing.xs : 0) {
        ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
          if filter != .fresh, fresh > 0, index == fresh {
            FreshSeam().padding(.vertical, Spacing.xs)
          }
          FollowEntryRow(entry: entry, follow: page.follow, isNew: entry.isNew(since: seenBefore))
            .opacity(shown ? 1 : 0)
            .offset(y: shown ? 0 : Motion.riseDistance)
            .animation(Motion.arrive.delay(min(Double(index), 12) * 0.035), value: shown)
        }
      }
      .onAppear { shown = true }
    }
  }

  private var shownEntries: [FollowPage.Entry] {
    switch filter {
    case .all: page.entries
    case .unsaved: page.entries.filter { $0.item == nil }
    case .fresh: page.entries.filter { $0.isNew(since: seenBefore) }
    }
  }
}

/// The line between what is new and what was seen.
private struct FreshSeam: View {
  var body: some View {
    LinearGradient(
      colors: [Palette.lineStrong, Palette.lineStrong.opacity(0)], startPoint: .leading, endPoint: .trailing
    )
    .frame(height: 1)
    .frame(maxWidth: 680)
  }
}

/// One episode: a click takes in one not in the library, through the import card, and opens one that is. A new
/// one's dot hangs in the margin, so every row lines up with the head above.
private struct FollowEntryRow: View {
  @Environment(\.takeIn) private var takeIn
  @Environment(\.openPage) private var openPage
  let entry: FollowPage.Entry
  let follow: Follow
  let isNew: Bool
  @State private var hovering = false

  var body: some View {
    Button(action: act) {
      HStack(alignment: follow.source.kind == .article ? .top : .center, spacing: Spacing.m) {
        switch follow.source.kind {
        case .video: video
        case .audio: episode
        case .article: article
        }
        Spacer(minLength: Spacing.s)
        action
      }
      .padding(.vertical, follow.source.isChannel ? 4 : 12)
      .padding(.trailing, Spacing.xs)
      .overlay(alignment: follow.source.kind == .article ? .topLeading : .leading) {
        if isNew {
          Circle().fill(Palette.ink).frame(width: Size.dot, height: Size.dot)
            .offset(x: -Spacing.l + Size.dot / 2, y: follow.source.kind == .article ? 18 : 0)
        }
      }
      .background(
        RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
          .fill(hovering ? Palette.fill : Color.clear)
          .padding(.horizontal, -Spacing.xs)
      )
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .onHover { hovering = $0 }
    .animation(Motion.quick, value: hovering)
    .disabled(entry.item == nil && takeIn == nil)
    .contextMenu {
      if let item = entry.item {
        Button(.loci("follow.open")) { openPage(.item(item)) }
      } else if let takeIn {
        Button(.loci("follow.take")) { takeIn.link(entry.episode.link) }
      }
      Link(destination: entry.episode.link) { Text(.loci("follow.openInBrowser")) }
      Button(.loci("item.copyLink")) { copyLink(entry.episode.link) }
    }
  }

  private var video: some View {
    HStack(alignment: .center, spacing: Spacing.m) {
      EpisodeThumbnail(episode: entry.episode, fallback: follow.picture)
        .flightMark(.episode(entry.episode.key))
      VStack(alignment: .leading, spacing: 6) {
        Text(serif: entry.episode.title, Typography.chapterTitle)
          .foregroundStyle(Palette.ink)
          .lineLimit(2)
          .multilineTextAlignment(.leading)
        if let published = entry.episode.published {
          EpisodeDate.day(published).font(Typography.caption).foregroundStyle(Palette.inkMuted)
        }
      }
    }
  }

  private var episode: some View {
    HStack(alignment: .firstTextBaseline, spacing: Spacing.m) {
      Text(verbatim: entry.episode.published.map { EpisodeDate.short($0) } ?? "")
        .font(Typography.clock)
        .foregroundStyle(Palette.inkMuted)
        .frame(width: 44, alignment: .leading)
        .background {
          Color.clear.frame(width: 36, height: 36).flightMark(.episode(entry.episode.key))
        }
      Text(verbatim: entry.episode.title).font(Typography.cardTitle)
        .foregroundStyle(Palette.ink)
        .lineLimit(1)
      Spacer(minLength: Spacing.s)
      Text(verbatim: entry.episode.length.map(MediaTime.text) ?? "")
        .font(Typography.clock)
        .foregroundStyle(Palette.inkMuted)
    }
  }

  private var article: some View {
    HStack(alignment: .top, spacing: Spacing.m) {
      Text(verbatim: entry.episode.published.map { EpisodeDate.short($0) } ?? "")
        .font(Typography.clock)
        .foregroundStyle(Palette.inkMuted)
        .frame(width: 44, alignment: .leading)
        .padding(.top, 2)
        .background {
          Color.clear.frame(width: 36, height: 36).flightMark(.episode(entry.episode.key))
        }
      VStack(alignment: .leading, spacing: 4) {
        Text(verbatim: entry.episode.title)
          .font(Typography.cardTitle)
          .foregroundStyle(Palette.ink)
          .lineLimit(2)
          .multilineTextAlignment(.leading)
        if let summary = entry.episode.summary, !summary.isEmpty {
          Text(verbatim: summary)
            .font(Typography.caption)
            .foregroundStyle(Palette.inkMuted)
            .lineLimit(2)
            .multilineTextAlignment(.leading)
        }
      }
      Spacer(minLength: Spacing.s)
      if entry.episode.picture != nil {
        EpisodeThumbnail(episode: entry.episode, fallback: nil, width: 88, ratio: 10 / 16)
      }
    }
  }

  private func copyLink(_ url: URL) {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(url.absoluteString, forType: .string)
  }

  @ViewBuilder private var action: some View {
    if entry.item != nil {
      Image(systemName: "checkmark.circle")
        .font(.system(size: 19, weight: .regular))
        .foregroundStyle(Palette.inkMuted)
        .frame(width: 26, height: 26)
        .transition(.scale(scale: 0.4).combined(with: .opacity))
        .help(Text(.loci("follow.inLibrary")))
    } else {
      Image(systemName: Symbols.add)
        .font(.system(size: 12, weight: .bold))
        .foregroundStyle(Palette.ink)
        .frame(width: 26, height: 26)
        .background(Circle().fill(Palette.fillStrong))
        .opacity(hovering && takeIn != nil ? 1 : 0)
        .scaleEffect(hovering ? 1 : 0.7)
        .help(Text(.loci("follow.take")))
    }
  }

  private func act() {
    if let item = entry.item {
      openPage(.item(item))
    } else {
      takeIn?.link(entry.episode.link)
    }
  }
}
