import AVKit
import LociModel
import LociReaderKit
import SwiftUI

/// The speed, stepping up on each click and back to the start after the fastest.
struct SpeedChip: View {
  let player: Player

  var body: some View {
    Chip(action: {
      player.set(player.speed == .double ? .half : player.speed.faster)
    }) {
      Text(verbatim: player.speed.label).font(.system(size: 12, weight: .medium).monospacedDigit())
    }
    .help(Text(.loci("player.speed")))
  }
}

/// Which subtitles show: the captions symbol, filled while they do, opening a menu of the three ways and none, how
/// they look, and the keys the player answers to.
struct SubtitleMenuButton: View {
  let model: StageModel
  @Binding var shortcutsOpen: Bool

  var body: some View {
    RoundIconButton(
      symbol: model.subtitlesShown ? Symbols.subtitlesShown : Symbols.subtitles, title: .loci("caption.word"),
      symbolSize: 15
    ) { withAnimation(Motion.quick) { model.menuOpen.toggle() } }
    .overlay(alignment: .bottomTrailing) {
      if model.menuOpen {
        SubtitleMenu(model: model, showShortcuts: { shortcutsOpen = true })
          .offset(x: Spacing.xs, y: -Size.controlButton - Size.scrubberHeight)
          .alignmentGuide(.bottom) { $0[.bottom] }
          .transition(.scale(scale: 0.96, anchor: .bottomTrailing).combined(with: .opacity))
      }
    }
    .popover(isPresented: $shortcutsOpen, arrowEdge: .top) { VideoShortcutHelp() }
    .zIndex(1)
  }
}

/// Original, side by side, translation, or no subtitles over the picture; then how they look, and the keys.
private struct SubtitleMenu: View {
  let model: StageModel
  let showShortcuts: () -> Void

  private var hasTranslation: Bool { model.transcript?.translation != nil }

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      ForEach(SubtitleMode.allCases, id: \.self) { mode in
        let allowed = mode == .original || hasTranslation
        let active = model.subtitlesShown && (hasTranslation ? model.subtitles == mode : mode == .original)
        entry(mode.name, on: active, enabled: allowed) {
          model.subtitles = mode
          model.subtitlesShown = true
        }
      }
      entry(.loci("subtitles.off"), on: !model.subtitlesShown, key: "C") { model.subtitlesShown = false }
      divider
      entry(.loci("caption.title"), on: model.styling, action: model.openStyle)
      entry(.loci("player.shortcuts"), on: false, action: showShortcuts)
    }
    .padding(5)
    .frame(width: 184)
    .background(
      RoundedRectangle(cornerRadius: Radius.group, style: .continuous).fill(Palette.floating)
        .shadow(color: .black.opacity(0.3), radius: 24, y: 14)
    )
    .overlay(
      RoundedRectangle(cornerRadius: Radius.group, style: .continuous).strokeBorder(
        Palette.lineStrong, lineWidth: Size.hairline)
    )
    .fixedSize()
  }

  private var divider: some View {
    Rectangle().fill(Palette.lineStrong).frame(height: Size.hairline).padding(.horizontal, Spacing.xs)
      .padding(.vertical, 5)
  }

  private func entry(
    _ title: LocalizedStringResource, on: Bool, enabled: Bool = true, key: String? = nil,
    action: @escaping () -> Void
  ) -> some View {
    MenuEntry(title: title, on: on, enabled: enabled, key: key) {
      action()
      withAnimation(Motion.quick) { model.menuOpen = false }
    }
  }
}

/// A row of a small menu: a check when on, a gray wash under the pointer.
private struct MenuEntry: View {
  let title: LocalizedStringResource
  let on: Bool
  var enabled = true
  /// The key that does the same, written faintly at the end.
  var key: String?
  let choose: () -> Void
  @State private var hovering = false

  var body: some View {
    Button(action: choose) {
      HStack(spacing: Spacing.xs) {
        Text(verbatim: on ? "✓" : "").font(.system(size: 12)).foregroundStyle(Palette.ink)
          .frame(width: 12)
        Text(title).font(.system(size: 13)).foregroundStyle(enabled ? Palette.ink : Palette.inkFaint)
        Spacer(minLength: Spacing.s)
        if let key {
          Text(verbatim: key).font(.system(size: 11.5, weight: .medium)).foregroundStyle(Palette.inkFaint)
        }
      }
      .padding(.horizontal, Spacing.xs)
      .frame(height: 26)
      .background(
        RoundedRectangle(cornerRadius: Radius.thumbnail).fill(hovering && enabled ? Palette.fillStrong : .clear)
      )
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .disabled(!enabled)
    .onHover { hovering = $0 }
  }
}

/// Compact popover listing video playback keyboard shortcuts.
struct VideoShortcutHelp: View {
  private let rows: [(key: String, label: LocalizedStringResource)] = [
    ("Space", .loci("player.shortcutPlay")),
    ("← / →", .loci("player.shortcutSeek")),
    ("< / >", .loci("player.shortcutSpeed")),
    ("C", .loci("player.shortcutSubtitles")),
    ("K", .loci("player.shortcutKeyPoints")),
    ("F", .loci("player.shortcutFullScreen")),
    ("⌘F", .loci("player.shortcutSearch")),
  ]

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      ForEach(rows, id: \.key) { row in
        HStack(spacing: Spacing.m) {
          Text(verbatim: row.key)
            .font(.system(size: 11.5, weight: .semibold).monospacedDigit())
            .foregroundStyle(Palette.ink)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(RoundedRectangle(cornerRadius: 4).fill(Palette.fillStrong))
          Spacer(minLength: Spacing.s)
          Text(row.label)
            .font(.system(size: 12))
            .foregroundStyle(Palette.inkMuted)
        }
      }
    }
    .padding(Spacing.s)
    .frame(width: 210)
  }
}

/// Under a title: who made it, where it was published, and a link to the original.
struct ItemMeta: View {
  let item: Item

  var body: some View {
    HStack(spacing: 6) {
      if let site = item.site {
        SourceName(item: item, name: site)
        if !parts.isEmpty { Text(verbatim: "·").foregroundStyle(Palette.inkFaint) }
      }
      Text(verbatim: parts.joined(separator: " · ")).lineLimit(1)
      if let source = item.source {
        Button {
          NSWorkspace.shared.open(source)
        } label: {
          Image(systemName: Symbols.external).font(.system(size: 12)).foregroundStyle(Palette.inkMuted)
        }
        .buttonStyle(.plain)
        .help(Text(.loci("item.openOriginal")))
      }
    }
    .font(.system(size: 11.5).monospacedDigit())
    .foregroundStyle(Palette.inkMuted)
  }

  private var parts: [String] {
    var parts = item.authors.filter { $0 != item.site }
    if let host = item.source?.host() { parts.append(host.replacing(/^www\./, with: "")) }
    return parts
  }
}

/// The video's frames, drawn by AVKit with no controls of its own.
struct VideoSurface: NSViewRepresentable {
  let player: AVPlayer

  func makeNSView(context: Context) -> AVPlayerView {
    let view = AVPlayerView()
    view.controlsStyle = .none
    view.videoGravity = .resizeAspect
    view.player = player
    return view
  }

  func updateNSView(_ view: AVPlayerView, context: Context) {
    if view.player !== player { view.player = player }
  }
}
