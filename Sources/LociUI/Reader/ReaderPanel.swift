import AppKit
import LociModel
import SwiftUI

/// The pages of the side column beside text.
enum SideTab: Hashable {
  case keyPoints, highlights
}

/// Beside an item: its key points, or every highlight left on it.
struct ReaderPanel: View {
  let content: ContentRef
  /// The item being read, for the card of the thought on the whole of it.
  var item: Item?
  /// The thought on the whole item, if there is one.
  var whole: Note?
  let notes: [PlacedNote]
  /// The item's pictures by their address, for highlights over pictures.
  var images: [String: NSImage] = [:]
  let keyPoints: KeyPointsPage?
  /// `nil` for what has no key points, such as a paper; the panel then has no page for them.
  let openKeyPoint: ((KeyPoint) -> Void)?
  @Binding var tab: SideTab
  /// The highlight chosen last, and a serial that changes each time it is chosen again.
  let chosen: ChosenNote?
  let reveal: (PlacedNote) -> Void
  let collapse: () -> Void
  @State private var visited: Set<SideTab> = []

  private struct PlacedNoteKey: Equatable {
    let note: Note
    let range: NSRange?
    let original: NSRange?
    let pictures: [String]
  }

  private enum TabKey: Equatable {
    case keyPoints(item: EntityID, page: KeyPointsPage?, hasOpen: Bool)
    case highlights(
      content: ContentRef, item: Item?, whole: Note?, notes: [PlacedNoteKey], imageKeys: [String], chosen: ChosenNote?)
  }

  private var shownTabs: [SideTab] {
    let active = visited.union([tab])
    return Self.tabOrder.filter { active.contains($0) && ($0 != .keyPoints || openKeyPoint != nil) }
  }

  var body: some View {
    VStack(spacing: 0) {
      ReaderPanelHeader(tab: $tab, showKeyPoints: openKeyPoint != nil, collapse: collapse)
      TabDeckStage(active: tab, tabs: shownTabs, contentKey: tabKey) { target in
        tabView(for: target)
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    .onChange(of: tab, initial: true) { _, next in visited.insert(next) }
    .onChange(of: content) { _, _ in visited = [tab] }
    .background(Palette.canvas)
    .overlay(alignment: .leading) {
      Rectangle().fill(Palette.lineStrong).frame(width: Size.hairline)
    }
  }

  private func tabKey(_ target: SideTab) -> TabKey {
    switch target {
    case .keyPoints:
      .keyPoints(item: content.item, page: keyPoints, hasOpen: openKeyPoint != nil)
    case .highlights:
      .highlights(
        content: content, item: item, whole: whole,
        notes: notes.map {
          PlacedNoteKey(note: $0.note, range: $0.range, original: $0.original, pictures: $0.pictures)
        },
        imageKeys: images.keys.sorted(), chosen: chosen)
    }
  }

  @ViewBuilder
  private func tabView(for target: SideTab) -> some View {
    switch target {
    case .keyPoints:
      KeyPointsPanel(item: content.item, media: nil, page: keyPoints, current: nil, frames: nil) { openKeyPoint?($0) }
    case .highlights:
      ReaderHighlightsTab(
        content: content, item: item, whole: whole, notes: notes, images: images, chosen: chosen, reveal: reveal)
    }
  }

  private static let tabOrder: [SideTab] = [.keyPoints, .highlights]
}

/// Header for `ReaderPanel` with cached localized labels so switching side tabs skips bundle plist lookups.
private struct ReaderPanelHeader: View {
  @Binding var tab: SideTab
  let showKeyPoints: Bool
  let collapse: () -> Void
  @Environment(\.locale) private var locale
  @Environment(\.reducesMotion) private var reduceMotion
  @Namespace private var thumb

  private var options: [(value: SideTab, key: String)] {
    (showKeyPoints ? [(.keyPoints, "panel.keyPoints")] : []) + Self.baseTabs
  }

  var body: some View {
    let collapseLabel = LociCopy.string("panel.collapse", locale: locale)
    ZStack {
      if options.count == 1, let only = options.first {
        Text(verbatim: LociCopy.string(only.key, locale: locale))
          .font(.system(size: 13, weight: .medium))
          .foregroundStyle(Palette.ink)
      } else {
        HStack(spacing: 2) {
          ForEach(options, id: \.value) { option in
            let chosen = option.value == tab
            Button {
              withAnimation(reduceMotion ? nil : Motion.quick) { tab = option.value }
            } label: {
              Text(verbatim: LociCopy.string(option.key, locale: locale))
                .font(.system(size: 12, weight: chosen ? .medium : .regular))
                .foregroundStyle(chosen ? Palette.ink : Palette.inkMuted)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background {
                  if reduceMotion {
                    Capsule()
                      .fill(Palette.surface)
                      .cardShadow(Capsule())
                      .opacity(chosen ? 1 : 0)
                  } else if chosen {
                    Capsule()
                      .fill(Palette.surface)
                      .cardShadow(Capsule())
                      .matchedGeometryEffect(id: "thumb", in: thumb)
                  }
                }
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(chosen ? .isSelected : [])
          }
        }
        .padding(2)
        .background(Capsule().fill(Palette.fillStrong))
      }
      HStack {
        Spacer(minLength: 0)
        PanelButton(title: .loci("panel.collapse"), cachedLabel: collapseLabel, action: collapse)
      }
    }
    .padding(.horizontal, Spacing.s)
    .frame(height: 56)
  }

  private static let baseTabs: [(value: SideTab, key: String)] = [
    (.highlights, "panel.highlights")
  ]
}

private struct ReaderHighlightsTab: View {
  let content: ContentRef
  let item: Item?
  let whole: Note?
  let notes: [PlacedNote]
  let images: [String: NSImage]
  let chosen: ChosenNote?
  let reveal: (PlacedNote) -> Void
  @State private var selected: EntityID?

  init(
    content: ContentRef, item: Item?, whole: Note?, notes: [PlacedNote], images: [String: NSImage],
    chosen: ChosenNote?, reveal: @escaping (PlacedNote) -> Void
  ) {
    self.content = content
    self.item = item
    self.whole = whole
    self.notes = notes
    self.images = images
    self.chosen = chosen
    self.reveal = reveal
    _selected = State(initialValue: chosen?.note)
  }

  var body: some View {
    ScrollViewReader { proxy in
      ScrollView {
        Group {
          if notes.count < 200 {
            VStack(alignment: .leading, spacing: Spacing.xs) { cards }
          } else {
            LazyVStack(alignment: .leading, spacing: Spacing.xs) { cards }
          }
        }
        .padding(.horizontal, Spacing.s)
        .padding(.bottom, Spacing.l)
      }
      .scrollIndicators(.never)
      .onChange(of: chosen) { _, chosen in
        guard let chosen else { return }
        selected = chosen.note
        withAnimation(Motion.standard) { proxy.scrollTo(chosen.note, anchor: .center) }
      }
    }
  }

  @ViewBuilder private var cards: some View {
    if let item { WholeCard(item: item, thought: whole?.thought) }
    ForEach(notes) { placed in
      NoteCard(
        content: content, placed: placed, images: images, selected: selected == placed.id,
        writing: chosen?.writing == true && chosen?.note == placed.id,
        flash: chosen?.note == placed.id ? chosen?.serial : nil
      ) {
        selected = placed.id
        if placed.range != nil { reveal(placed) }
      }
      .id(placed.id)
    }
  }
}

/// A highlight chosen in the text, so its card comes into view and flashes; a new serial does it again.
struct ChosenNote: Equatable {
  let note: EntityID
  let serial: Int
  /// Just highlighted where there is no bar to write in, so the card's field is ready for typing.
  var writing = false
}

/// The square button that folds the panel away, or brings it back.
struct PanelButton: View {
  let title: LocalizedStringResource
  var cachedLabel: String?
  let action: () -> Void
  @State private var hovering = false

  var body: some View {
    let label = cachedLabel.map(Text.init(verbatim:)) ?? Text(title)
    Button(action: action) {
      Image(systemName: Symbols.panel)
        .font(.system(size: 14))
        .foregroundStyle(hovering ? Palette.ink : Palette.inkMuted)
        .frame(width: Size.iconButton, height: Size.iconButton)
        .background(RoundedRectangle(cornerRadius: Radius.row).fill(hovering ? Palette.fillStrong : .clear))
        .contentShape(Rectangle())
    }
    .buttonStyle(PressStyle())
    .onHover { hovering = $0 }
    .help(label)
    .accessibilityLabel(label)
  }
}
