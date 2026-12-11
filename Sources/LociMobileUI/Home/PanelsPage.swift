import LociGlance
import LociModel
import SwiftUI

/// A home's deck of next-up cards on top, then its panels: 「首页」 for the chat, the 「面板」 half of a project.
/// The panels follow this device's own order; holding one lifts it, to be dropped in front of another. A panel
/// opened out grows where it is, pushing those under it down; folding one that reaches above the screen brings
/// its top back into view. In a wide window they take two columns, each panel going into the shorter one.
struct PanelsPage<Header: View>: View {
  @Environment(MobileShell.self) private var shell
  @Environment(\.mobileLayout) private var layout
  @Environment(\.chromeInsets) private var insets
  @Environment(\.host) private var host
  @Environment(\.panelOrder) private var store
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.panelOpening) private var startOpening
  let home: Home
  let projects: ProjectBar?
  var top: CGFloat?
  @ViewBuilder var header: Header
  @State private var deck: Feed<[NextUp]>?
  @State private var column: Feed<PanelColumn>?
  @State private var kept: [PanelPlace]?
  @State private var heights: [PanelPlace: CGFloat] = [:]
  @State private var opening: PanelOpening?
  @State private var tops = PanelTops()

  var body: some View {
    ScrollViewReader { reader in
      page(reader)
    }
  }

  private func page(_ reader: ScrollViewProxy) -> some View {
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
              columns(of: slots, refreshing: column.refreshing, reader: reader)
            } else {
              ForEach(slots, id: \.place) { slot in
                card(slot, in: slots, refreshing: column.refreshing, reader: reader)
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
    .task(id: home) {
      guard let store else { return }
      if kept != nil, tops.loadedHome == home { return }
      let mutation = tops.localMutation
      let loaded = await PanelOrderStore.shared.load(from: store, home: home)
      guard !Task.isCancelled, tops.localMutation == mutation else { return }
      tops.loadedHome = home
      kept = loaded
    }
    .subscribing(WatchNextUps(of: home), into: $deck)
    .subscribing(WatchPanelColumn(of: home), into: $column)
  }

  /// The panels side by side in `layout.columns` columns, each in the one shortest so far.
  private func columns(of slots: [PanelSlot], refreshing: Set<String>, reader: ScrollViewProxy) -> some View {
    let placed = PanelColumns.assign(slots.map { heights[$0.place] }, columns: layout.columns)
    return HStack(alignment: .top, spacing: Metrics.gap) {
      ForEach(0..<layout.columns, id: \.self) { column in
        LazyVStack(spacing: Metrics.gap) {
          ForEach(slots.indices.filter { placed[$0] == column }, id: \.self) { index in
            card(slots[index], in: slots, refreshing: refreshing, reader: reader)
              .onGeometryChange(for: CGFloat.self, of: \.size.height) { heights[slots[index].place] = $0 }
          }
        }
        .frame(maxWidth: .infinity, alignment: .top)
      }
    }
  }

  private func card(_ slot: PanelSlot, in slots: [PanelSlot], refreshing: Set<String>, reader: ScrollViewProxy)
    -> some View
  {
    let place = slot.place
    let open = (opening ?? startOpening).isOpen(place)
    return PanelSlotView(slot: slot, home: home, refreshing: refreshing, open: open) {
      toggle(place, folding: open, reader: reader)
    }
    .id(place)
    .onGeometryChange(for: CGFloat.self, of: { $0.frame(in: .scrollView).minY }) { tops.values[place] = $0 }
    .draggable(PanelDrag(slot.place).text) {
      PanelDragPreview(slot: slot)
    }
    .dropDestination(for: String.self) { dropped, _ in
      guard let moved = dropped.first.flatMap(PanelDrag.init(text:)) else { return false }
      move(moved.place, before: slot.place, in: slots.map(\.place))
      return true
    }
  }

  /// Opens a panel out or folds it, springing the panels under it along. A panel folded while its top is above
  /// the screen is scrolled back to its top, so the person is not left among the panels below it.
  private func toggle(_ place: PanelPlace, folding: Bool, reader: ScrollViewProxy) {
    var next = opening ?? startOpening
    next.toggle(place)
    let above = folding && (tops.values[place] ?? 0) < insets.contentTop
    withAnimation(Motion.spring(reduced: reduceMotion)) {
      opening = next
      if above { reader.scrollTo(place, anchor: .top) }
    }
  }

  /// Keeps the new order on this device; the Mac's order stays as it was.
  private func move(_ place: PanelPlace, before target: PanelPlace, in places: [PanelPlace]) {
    let order = PanelOrder.moving(place, before: target, in: places)
    guard order != places else { return }
    withAnimation(Motion.spring(reduced: reduceMotion)) { kept = order }
    guard let store else { return }
    tops.loadedHome = home
    tops.localMutation &+= 1
    PanelOrderStore.shared.keep(order, of: home, in: store)
  }

  /// Asks for every panel of the page to be refreshed in the background.
  private func refresh() async {
    guard let slots = column?.value?.slots else { return }
    let refs: [PanelRef] = slots.compactMap { slot in
      switch slot {
      case .panel(let panel): PanelRef(panel.name, in: home)
      case .pinned(let project, let panel): PanelRef(panel.name, in: .project(project))
      case .reading: nil
      }
    }
    let host = host
    await withTaskGroup(of: Void.self) { group in
      for ref in refs {
        group.addTask { _ = try? await host.run(RefreshPanel(ref)) }
      }
    }
  }
}

/// Non-observed storage for panel card scroll positions and order-load tracking so scrolling and background
/// saves never invalidate `PanelsPage.body`.
@MainActor
private final class PanelTops {
  var values: [PanelPlace: CGFloat] = [:]
  var loadedHome: Home?
  var localMutation: UInt64 = 0
}

/// Runs panel order reads and atomic disk saves off the main actor in strict submission order so rapid
/// reorders never race each other or drop after `PanelsPage` is recreated.
final class PanelOrderStore: Sendable {
  private enum Operation: Sendable {
    case load(store: any PanelOrdering, home: Home, reply: CheckedContinuation<[PanelPlace], Never>)
    case keep(order: [PanelPlace], home: Home, store: any PanelOrdering)
  }

  private actor Worker {
    func run(_ stream: AsyncStream<Operation>) async {
      for await operation in stream {
        switch operation {
        case .load(let store, let home, let reply):
          reply.resume(returning: store.order(of: home))
        case .keep(let order, let home, let store):
          try? store.keep(order, of: home)
        }
      }
    }
  }

  static let shared = PanelOrderStore()
  private let operations: AsyncStream<Operation>.Continuation

  init() {
    let (stream, continuation) = AsyncStream.makeStream(of: Operation.self)
    operations = continuation
    let worker = Worker()
    Task { await worker.run(stream) }
  }

  deinit {
    operations.finish()
  }

  func load(from store: any PanelOrdering, home: Home) async -> [PanelPlace] {
    await withCheckedContinuation { reply in
      operations.yield(.load(store: store, home: home, reply: reply))
    }
  }

  func keep(_ order: [PanelPlace], of home: Home, in store: any PanelOrdering) {
    operations.yield(.keep(order: order, home: home, store: store))
  }
}

extension PanelsPage where Header == EmptyView {
  init(home: Home, projects: ProjectBar?) {
    self.init(home: home, projects: projects) { EmptyView() }
  }
}

/// One place on a page of panels: the app's own 「接着读」, or a panel Loci keeps.
struct PanelSlotView: View {
  let slot: PanelSlot
  let home: Home
  let refreshing: Set<String>
  let open: Bool
  let toggle: () -> Void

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
    PanelCard(panel: panel, refreshing: refreshing.contains(key), open: open, toggle: toggle)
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
    .solidCardFace()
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
