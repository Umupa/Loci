import AppKit
import LociModel
import SwiftUI

/// A panel's frame keeps whole rows readable and previews the overflow until the panel is opened out. A panel
/// the person stood at a height of their own is that tall on every page, whatever the page holds.
struct PanelFrame<Marks: View, Content: View>: View {
  let title: Text
  /// Static fetch time, used when the caller supplies a fixed `PanelDataTime` directly.
  var time: PanelDataTime?
  /// Data sources observed exclusively by the header time mark so source ticks never re-evaluate the card.
  var sources: Set<SourceKey> = []
  /// Whether `content` manages its own per-page `PanelClipLayout` (as `PanelPager` does).
  var isPaged = false
  /// Cross-fade generation incremented when the non-item shape of the panel changes.
  var faceGeneration = 0
  /// Dims content while the panel is refreshing in the background.
  var refreshing = false
  /// Item drag coordinator reported directly by `PanelClipLayout` during `placeSubviews`.
  var carry: ItemCarry?
  let menu: [PanelMenu]
  let choose: (PanelMenu) -> Void
  @ViewBuilder var marks: Marks
  @ViewBuilder var content: Content
  @Environment(\.reducesMotion) private var reduceMotion
  @Environment(\.panelHeightSlot) private var heightSlot
  @Environment(\.panelSizing) private var sizing
  @State private var open: Bool
  @State private var hover = PanelHover()
  @State private var layoutMetrics = PanelLayoutMetrics()
  @State private var toggleBox = PanelToggleBox()
  /// The height the bottom edge is being dragged to, while it is.
  @State private var reaching: CGFloat?

  /// `open` starts the panel opened out, for a snapshot.
  init(
    title: Text, time: PanelDataTime? = nil, sources: Set<SourceKey> = [], isPaged: Bool = false,
    faceGeneration: Int = 0, refreshing: Bool = false, carry: ItemCarry? = nil,
    menu: [PanelMenu], open: Bool = false,
    choose: @escaping (PanelMenu) -> Void, @ViewBuilder marks: () -> Marks, @ViewBuilder content: () -> Content
  ) {
    self.title = title
    self.time = time
    self.sources = sources
    self.isPaged = isPaged
    self.faceGeneration = faceGeneration
    self.refreshing = refreshing
    self.carry = carry
    self.menu = menu
    self.choose = choose
    self.marks = marks()
    self.content = content()
    _open = State(initialValue: open)
  }

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: Radius.panel, style: .continuous)
    let keptHeight = heightSlot?.height ?? sizing?.height
    let standing = reaching ?? keptHeight
    let shut = !open || reaching != nil
    let hasSizing = heightSlot != nil || sizing != nil
    let _ = { toggleBox.action = toggle }()
    let clipSpec = PanelClipSpec(
      open: open, shut: shut, standing: standing, metrics: layoutMetrics, carry: carry, toggle: toggleBox)
    VStack(alignment: .leading, spacing: 0) {
      header.padding(.bottom, 14)
      PanelBodyAndButtonLayout(
        reserveButton: keptHeight != nil, buttonHeight: OpenOutButton.barHeight(open: open), metrics: layoutMetrics
      ) {
        clippedContent(spec: clipSpec)
        Color.clear
          .overlay {
            OpenOutButton(open: open, action: toggle)
              .padding(.top, open ? Spacing.xs : Spacing.xxs)
              .padding(.bottom, Spacing.s - Spacing.xxs)
          }
          .clipped()
      }
      .coordinateSpace(.named(PanelRowBounds.space))
      .overlay(alignment: .topLeading) {
        if let carry { CarriedItem(carry: carry) }
      }
    }
    .padding(.horizontal, 20)
    .padding(.top, 20)
    .padding(.bottom, Spacing.xxs)
    .background(Palette.surface)
    .clipShape(shape)
    .overlay(shape.strokeBorder(Palette.bubbleEdge, lineWidth: Size.hairline))
    .contentShape(shape)
    .onHover { hovering in withAnimation(reduceMotion ? nil : Motion.quick) { hover.pointed = hovering } }
    .overlay(alignment: .bottom) {
      if hasSizing {
        PanelBottomEdge(
          reaching: $reaching,
          begin: {
            let from = layoutMetrics.displayedHeight
            open = false
            return from
          },
          settle: { applyResize($0) },
          reset: { withAnimation(reduceMotion ? nil : Motion.standard) { applyResize(nil) } })
      }
    }
    .contextMenu {
      ForEach(menu, id: \.self) { entry in
        if entry == .moveToTop, menu.count > 1 { Divider() }
        Button {
          choose(entry)
        } label: {
          Text(entry.name)
        }
      }
    }
  }

  @ViewBuilder private func clippedContent(spec: PanelClipSpec) -> some View {
    Group {
      if isPaged {
        content
          .environment(\.panelClipSpec, spec)
          .environment(\.panelHover, hover)
      } else {
        PanelClipLayout(
          open: spec.open, shut: spec.shut, standing: spec.standing, headerOffset: 0,
          metrics: spec.metrics, carry: spec.carry
        ) {
          content.environment(\.panelHover, hover)
          PanelFadeStrip()
            .layoutValue(key: PanelClipRoleKey.self, value: .fadeOverlay)
          Color.clear
            .contentShape(Rectangle())
            .onTapGesture(perform: toggle)
            .layoutValue(key: PanelClipRoleKey.self, value: .tapOverlay)
        }
        .clipShape(PanelVerticalClip(clipVertically: spec.shut))
        .contentShape(PanelVerticalClip(clipVertically: spec.shut))
      }
    }
    .id(faceGeneration)
    .transition(.opacity)
    .opacity(refreshing ? 0.5 : 1)
    .animation(reduceMotion ? nil : .easeInOut(duration: 0.45), value: faceGeneration)
    .animation(reduceMotion ? nil : Motion.quick, value: refreshing)
  }

  private var header: some View {
    HStack(spacing: Spacing.xs) {
      marks
      title.font(.system(size: 14, weight: .medium)).foregroundStyle(Palette.ink).lineLimit(1)
      Spacer(minLength: 0)
      if let time {
        PanelTimeMark(time: time)
      } else if !sources.isEmpty {
        PanelCardTimeMark(sources: sources)
      }
    }
    .frame(height: Size.siteMark)
  }

  private func applyResize(_ height: CGFloat?) {
    if let heightSlot {
      heightSlot.resize(height)
    } else {
      sizing?.resize(height)
    }
  }

  private func toggle() {
    withAnimation(reduceMotion ? nil : Motion.standard) { open.toggle() }
  }
}

extension EnvironmentValues {
  /// Clip parameters passed from `PanelFrame` to `PanelPager` for single-pass paged layout.
  @Entry var panelClipSpec: PanelClipSpec?
}

/// The chevron under a cut panel, sitting over its fading preview; it turns over once the panel is open.
private struct OpenOutButton: View {
  let open: Bool
  let action: () -> Void
  @State private var pointed = false

  static func barHeight(open: Bool) -> CGFloat {
    20 + (open ? Spacing.xs : Spacing.xxs) + (Spacing.s - Spacing.xxs)
  }

  var body: some View {
    Button(action: action) {
      Image(systemName: Symbols.unfold)
        .font(.system(size: 10, weight: .semibold))
        .rotationEffect(.degrees(open ? 180 : 0))
        .foregroundStyle(pointed ? Palette.ink : Palette.inkFaint)
        .frame(width: 40, height: 20)
        .background {
          Capsule().fill(Palette.surface).overlay(Capsule().fill(Palette.ink.opacity(pointed ? 0.09 : 0.05)))
        }
        .overlay(Capsule(style: .circular).strokeBorder(Palette.bubbleEdge, lineWidth: Size.hairline))
        .contentShape(.capsule)
    }
    .buttonStyle(PressStyle(scale: 0.92))
    .onHover { pointed = $0 }
    .accessibilityLabel(Text(.loci(open ? "panels.close" : "panels.open")))
  }
}

/// A panel Loci keeps. When Loci rewrites it, the new rows fade in over the old; the items in it change in
/// place, and the person's edits show at once.
struct PanelCard: View, Equatable {
  let panel: Panel
  var refreshing = false
  let actions: PanelActions
  /// Static line marks fallback when not backed by a per-panel `PanelMarkSlot`.
  var marks: [PanelLineKey: PanelLineMark] = [:]
  var open = false
  var page = 0
  @Environment(\.reducesMotion) private var reduceMotion
  @Environment(\.undoManager) private var undoManager
  @Environment(\.controlActiveState) private var activeState
  @Environment(\.panelItemIDs) private var itemIDs
  @Environment(\.changesAllowed) private var changesAllowed
  @Environment(\.panelHome) private var home
  @Environment(\.pinnedPanels) private var pinnedPanels
  @Environment(\.panelReadingsStore) private var readingsStore
  @Environment(\.panelReadingsHome) private var readingsHome
  @Environment(\.panelData) private var fallbackData
  @Environment(\.panelMarkSlot) private var markSlot
  @Environment(\.pinnedHere) private var pinnedHere
  @Environment(\.pinnedProject) private var pinnedProject
  @State private var editor: PanelEditor
  @State private var editingController: PanelEditing
  @State private var carry = ItemCarry()

  /// `arrived` starts Loci's items ringed as if they just came in, for a snapshot.
  init(
    panel: Panel, refreshing: Bool = false, actions: PanelActions, marks: [PanelLineKey: PanelLineMark] = [:],
    open: Bool = false, page: Int = 0, arrived: Set<String> = []
  ) {
    self.panel = panel
    self.refreshing = refreshing
    self.actions = actions
    self.marks = marks
    self.open = open
    self.page = page
    _editor = State(initialValue: PanelEditor(arrived: arrived))
    _editingController = State(initialValue: PanelEditing(panel: panel, arrived: arrived, marks: marks))
  }

  nonisolated static func == (lhs: PanelCard, rhs: PanelCard) -> Bool {
    lhs.panel == rhs.panel && lhs.refreshing == rhs.refreshing && lhs.actions == rhs.actions
      && lhs.marks == rhs.marks && lhs.open == rhs.open && lhs.page == rhs.page
  }

  var body: some View {
    let shown = editor.shown(panel)
    let activeHome = readingsStore != nil ? readingsHome : fallbackData.home
    let panelSources = panel.sources(of: activeHome)
    let isPaged: Bool =
      if case .pages = shown.body { true } else { false }
    let name = ref
    let actions = actions
    let editor = editor
    let undoManager = undoManager
    let itemIDs = itemIDs
    let markSlot = markSlot
    let fallbackMarks = marks
    let _ = editingController.updateHandlers(
      panel: shown,
      make: { edit in
        editor.make(edit, send: { await actions.edit(EditPanel(name, $0)) }, undoManager: undoManager)
      },
      mark: { line, mark in
        let current = markSlot?.marks[line] ?? fallbackMarks[line] ?? PanelLineMark()
        editor.mark(
          line, mark, was: current,
          send: { await actions.mark(MarkPanelLine(name, $0, $1)) }, undoManager: undoManager)
      },
      newID: itemIDs.make)
    PanelFrame(
      title: Text(verbatim: panel.title), sources: panelSources, isPaged: isPaged,
      faceGeneration: editor.faceGeneration, refreshing: refreshing, carry: carry,
      menu: menu, open: open, choose: choose
    ) {
      if let pinnedProject {
        ProjectSeal(
          symbol: pinnedProject.symbol, size: Size.siteMark, selected: true, locked: !pinnedProject.remembered)
      }
      if let progress = CheckProgress(shown) {
        CheckRing(progress: progress)
        if !panel.sources.isEmpty { SiteBadges(sites: panel.sources) }
      } else if !panel.sources.isEmpty {
        SiteBadges(sites: panel.sources)
      }
    } content: {
      rows(of: shown)
    }
    .environment(\.panelEditing, editingController)
    .environment(\.itemCarry, carry)
    .task(id: carry.carried != nil) {
      guard carry.carried != nil else { return }
      let escape = EscapeKey { carry.callOff() }
      defer { escape.stop() }
      while carry.carried != nil, !Task.isCancelled {
        carry.listen(
          escape: CGEventSource.keyState(.combinedSessionState, key: Board.escape),
          buttonDown: CGEventSource.buttonState(.combinedSessionState, button: .left))
        try? await Task.sleep(for: Board.listening)
      }
    }
    .onChange(of: activeState) { if activeState == .inactive { carry.callOff() } }
    .onChange(of: panel, initial: true) { editor.settle(on: panel) }
    .onChange(of: changesAllowed, initial: true) { syncEditingState() }
    .onChange(of: editor.arrived, initial: true) { syncEditingState() }
    .onChange(of: marks, initial: true) { syncEditingState() }
  }

  private func syncEditingState() {
    editingController.syncState(enabled: changesAllowed, arrived: editor.arrived, marks: marks)
  }

  @ViewBuilder private func rows(of shown: Panel) -> some View {
    switch shown.body {
    case .rows(let rows): PanelRows(rows: rows, actions: actions)
    case .pages(let pages): PanelPager(pages: pages, actions: actions, page: page).equatable()
    }
  }

  /// What the rows may do; nothing while the Mac behind the window cannot take changes.
  private var ref: PanelRef { PanelRef(panel.name, in: home) }

  /// A panel the chat's column shows for its project is pinned there.
  private var menu: [PanelMenu] {
    let slot: PanelSlot = if case .project(let id) = home, pinnedHere { .pinned(id, panel) } else { .panel(panel) }
    return PanelMenu.entries(for: slot, in: home, pinned: pinnedPanels.contains(panel.name))
  }

  private func choose(_ entry: PanelMenu) {
    switch entry {
    case .refresh: actions.refresh(ref)
    case .revise: actions.revise(panel)
    case .pin: actions.pin(ref, true)
    case .unpin: actions.pin(ref, false)
    case .moveToTop:
      if case .project(let id) = home, pinnedHere {
        actions.moveToTop(.pinned(id, panel))
      } else {
        actions.moveToTop(.panel(panel))
      }
    case .remove: actions.remove(ref)
    }
  }
}

/// Makes the id of an item the person adds to a panel.
struct PanelItemIDs: Sendable {
  let make: @Sendable () -> String

  static let random = PanelItemIDs { EntityID().description }
}

extension EnvironmentValues {
  @Entry var panelItemIDs = PanelItemIDs.random
}
