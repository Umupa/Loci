import LociGlance
import LociModel
import SwiftUI

/// A home's deck of next-up cards on top, then its panels: 「首页」 for the chat, the 「面板」 half of a project.
/// The panels follow this device's own order; holding one lifts it, to be dropped in front of another. In a wide
/// window they take two columns, each panel going into the shorter one.
struct PanelsPage<Header: View>: View {
  @Environment(MobileShell.self) private var shell
  @Environment(\.mobileLayout) private var layout
  @Environment(\.chromeInsets) private var insets
  @Environment(\.host) private var host
  @Environment(\.panelOrder) private var store
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  let home: Home
  let projects: ProjectBar?
  var top: CGFloat?
  @ViewBuilder var header: Header
  @State private var deck: Feed<[NextUp]>?
  @State private var column: Feed<PanelColumn>?
  @State private var kept: [PanelPlace]?
  @State private var heights: [PanelPlace: CGFloat] = [:]

  var body: some View {
    ScrollView {
      LazyVStack(spacing: Metrics.gap) {
        header
        if let cards = deck?.value, !cards.isEmpty {
          NextUpDeck(cards: cards, projects: projects)
            .frame(maxWidth: layout.columns > 1 ? 720 : nil)
        }
        if let column = column?.value {
          let slots = PanelOrder.arranged(column.slots, by: kept ?? [])
          Group {
            if layout.columns > 1 {
              columns(of: slots, refreshing: column.refreshing)
            } else {
              ForEach(slots, id: \.place) { slot in
                card(slot, in: slots, refreshing: column.refreshing)
              }
            }
          }
          .environment(\.panelContext, PanelContext(home: home, readings: column.readings, marks: column.marks))
        }
      }
    }
    .pageMargins(insets)
    .contentMargins(.top, top ?? insets.contentTop, for: .scrollContent)
    .refreshable { await refresh() }
    .onChange(of: shell.refreshRequest) { Task { await refresh() } }
    .onAppear { if kept == nil { kept = store?.order(of: home) } }
    .subscribing(WatchNextUps(of: home), into: $deck)
    .subscribing(WatchPanelColumn(of: home), into: $column)
  }

  /// The panels side by side in `layout.columns` columns, each in the one shortest so far.
  private func columns(of slots: [PanelSlot], refreshing: Set<String>) -> some View {
    let placed = PanelColumns.assign(slots.map { heights[$0.place] }, columns: layout.columns)
    return HStack(alignment: .top, spacing: Metrics.gap) {
      ForEach(0..<layout.columns, id: \.self) { column in
        VStack(spacing: Metrics.gap) {
          ForEach(slots.indices.filter { placed[$0] == column }, id: \.self) { index in
            card(slots[index], in: slots, refreshing: refreshing)
              .onGeometryChange(for: CGFloat.self, of: \.size.height) { heights[slots[index].place] = $0 }
          }
        }
        .frame(maxWidth: .infinity, alignment: .top)
      }
    }
  }

  private func card(_ slot: PanelSlot, in slots: [PanelSlot], refreshing: Set<String>) -> some View {
    PanelSlotView(slot: slot, home: home, refreshing: refreshing)
      .draggable(PanelDrag(slot.place).text) {
        PanelDragPreview(slot: slot)
      }
      .dropDestination(for: String.self) { dropped, _ in
        guard let moved = dropped.first.flatMap(PanelDrag.init(text:)) else { return false }
        move(moved.place, before: slot.place, in: slots.map(\.place))
        return true
      }
  }

  /// Keeps the new order on this device; the Mac's order stays as it was.
  private func move(_ place: PanelPlace, before target: PanelPlace, in places: [PanelPlace]) {
    let order = PanelOrder.moving(place, before: target, in: places)
    guard order != places else { return }
    try? store?.keep(order, of: home)
    withAnimation(Motion.spring(reduced: reduceMotion)) { kept = order }
  }

  /// Asks for every panel of the page to be refreshed in the background.
  private func refresh() async {
    guard let slots = column?.value?.slots else { return }
    for slot in slots {
      switch slot {
      case .panel(let panel): _ = try? await host.run(RefreshPanel(PanelRef(panel.name, in: home)))
      case .pinned(let project, let panel):
        _ = try? await host.run(RefreshPanel(PanelRef(panel.name, in: .project(project))))
      case .reading: break
      }
    }
  }
}

extension PanelsPage where Header == EmptyView {
  init(home: Home, projects: ProjectBar?) {
    self.init(home: home, projects: projects) { EmptyView() }
  }
}

/// One place on a page of panels: the app's own 「接着读」, or a panel Loci keeps.
struct PanelSlotView: View {
  @Environment(MobileShell.self) private var shell
  let slot: PanelSlot
  let home: Home
  let refreshing: Set<String>

  var body: some View {
    switch slot {
    case .reading(let items):
      ReadingPanel(items: items)
    case .panel(let panel):
      card(panel, ref: PanelRef(panel.name, in: home), key: panel.name)
    case .pinned(let project, let panel):
      let ref = PanelRef(panel.name, in: .project(project))
      card(panel, ref: ref, key: ref.key)
    }
  }

  /// `key` is how the column names the panel in what is refreshing and in the person's marks.
  private func card(_ panel: Panel, ref: PanelRef, key: String) -> some View {
    PanelCard(panel: panel, refreshing: refreshing.contains(key)) { frame in
      shell.expanded = ExpandedPanel(ref: ref, key: key, page: home, panel: panel, card: frame)
    }
    .environment(\.panelRef, ref)
    .environment(\.panelKey, key)
    .transformEnvironment(\.panelContext) { $0.home = ref.home }
  }
}

/// A panel being carried to a new place, as the words the drag carries.
struct PanelDrag: Equatable {
  let place: PanelPlace

  init(_ place: PanelPlace) {
    self.place = place
  }

  init?(text: String) {
    guard let place = try? JSONDecoder().decode(PanelPlace.self, from: Data(text.utf8)) else { return nil }
    self.place = place
  }

  var text: String {
    (try? JSONEncoder().encode(place)).map { String(decoding: $0, as: UTF8.self) } ?? ""
  }
}

/// What the finger carries while a panel is moved: its title on a small card.
private struct PanelDragPreview: View {
  let slot: PanelSlot

  var body: some View {
    HStack(spacing: 10) {
      if case .reading = slot {
        Text(.mobile("panel.reading")).font(Typeface.panelTitle)
      } else if let panel = slot.panel {
        if let site = panel.sources.first { SiteBadge(site: site) }
        Text(verbatim: panel.title).font(Typeface.panelTitle)
      }
    }
    .foregroundStyle(Ink.ink)
    .padding(.horizontal, 18)
    .frame(height: 56)
    .cardFace(corner: Metrics.cardCorner)
  }
}

extension PanelSlot {
  fileprivate var panel: Panel? {
    switch self {
    case .reading: nil
    case .panel(let panel), .pinned(_, let panel): panel
    }
  }
}
