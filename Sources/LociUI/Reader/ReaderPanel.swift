import AppKit
import LociModel
import SwiftUI

/// The pages of the side column beside text.
enum SideTab: Hashable {
  case highlights, chat
}

/// Beside an item: its key points and every highlight left on it in one list, or the chat about it.
struct ReaderPanel: View {
  let content: ContentRef
  /// The item being read, for the card of the thought on the whole of it and for the chat.
  var item: Item?
  /// The thought on the whole item, if there is one.
  var whole: Note?
  let notes: [PlacedNote]
  /// The item's pictures by their address, for highlights over pictures.
  var images: [String: NSImage] = [:]
  /// `nil` for what has no key points, such as a paper.
  let keyPoints: KeyPointsPage?
  /// Where a key point is in the text, as a character offset, so it falls among the highlights.
  var keyPointPlace: (KeyPoint) -> Int? = { _ in nil }
  let openKeyPoint: (KeyPoint) -> Void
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
    case highlights(
      content: ContentRef, item: Item?, whole: Note?, notes: [PlacedNoteKey], imageKeys: [String], chosen: ChosenNote?,
      keyPoints: KeyPointsPage?)
    case chat(Item?)
  }

  private var shownTabs: [SideTab] {
    let active = visited.union([tab])
    return Self.tabOrder.filter { active.contains($0) && ($0 != .chat || item != nil) }
  }

  var body: some View {
    VStack(spacing: 0) {
      ReaderPanelHeader(tab: $tab, chat: item != nil, collapse: collapse)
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
    case .highlights:
      .highlights(
        content: content, item: item, whole: whole,
        notes: notes.map {
          PlacedNoteKey(note: $0.note, range: $0.range, original: $0.original, pictures: $0.pictures)
        },
        imageKeys: images.keys.sorted(), chosen: chosen, keyPoints: keyPoints)
    case .chat:
      .chat(item)
    }
  }

  @ViewBuilder
  private func tabView(for target: SideTab) -> some View {
    switch target {
    case .highlights:
      MarksPage(
        content: content, item: item, whole: whole, keyPoints: keyPoints,
        marks: MarkList.ordered(
          keyPoints: keyPoints?.keyPoints?.points ?? [], at: keyPointPlace, notes: notes,
          at: { $0.original?.location ?? $0.range?.location }),
        images: images, chosen: chosen, openKeyPoint: openKeyPoint,
        openNote: { if $0.range != nil { reveal($0) } })
    case .chat:
      if let item { ChatPanel(item: item) }
    }
  }

  private static let tabOrder: [SideTab] = [.highlights, .chat]
}

/// Header for `ReaderPanel` with cached localized labels so switching side tabs skips bundle plist lookups.
private struct ReaderPanelHeader: View {
  @Binding var tab: SideTab
  let chat: Bool
  let collapse: () -> Void
  @Environment(\.locale) private var locale
  @Environment(\.reducesMotion) private var reduceMotion
  @Namespace private var thumb

  private var options: [(value: SideTab, key: String)] {
    [(.highlights, "panel.highlights")] + (chat ? [(.chat, "panel.chat")] : [])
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
                      .fill(Palette.thumb)
                      .cardShadow(Capsule())
                      .opacity(chosen ? 1 : 0)
                  } else if chosen {
                    Capsule()
                      .fill(Palette.thumb)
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
    .padding(.top, Size.topBarTop)
    .frame(height: Size.pageBar, alignment: .top)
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

  var body: some View {
    let label = cachedLabel.map(Text.init(verbatim:)) ?? Text(title)
    Button(action: action) {
      BarFace { Image(systemName: Symbols.panel) }
    }
    .buttonStyle(PressStyle())
    .help(label)
    .accessibilityLabel(label)
  }
}
