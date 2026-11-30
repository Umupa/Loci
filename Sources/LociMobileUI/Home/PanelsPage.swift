import LociModel
import SwiftUI

/// A home's deck of next-up cards on top, then its panels: 「首页」 for the chat, the 「面板」 half of a project.
struct PanelsPage<Header: View>: View {
  @Environment(\.chromeInsets) private var insets
  @Environment(\.host) private var host
  let home: Home
  let projects: ProjectBar?
  var top: CGFloat?
  @ViewBuilder var header: Header
  @State private var deck: Feed<[NextUp]>?
  @State private var column: Feed<PanelColumn>?

  var body: some View {
    ScrollView {
      LazyVStack(spacing: Metrics.gap) {
        header
        if let cards = deck?.value, !cards.isEmpty {
          NextUpDeck(cards: cards, projects: projects)
        }
        if let column = column?.value {
          ForEach(column.slots, id: \.place) { slot in
            PanelSlotView(slot: slot, home: home, refreshing: column.refreshing)
          }
          .environment(\.panelContext, PanelContext(home: home, readings: column.readings, marks: column.marks))
        }
      }
    }
    .pageMargins(insets)
    .contentMargins(.top, top ?? insets.contentTop, for: .scrollContent)
    .refreshable { await refresh() }
    .subscribing(WatchNextUps(of: home), into: $deck)
    .subscribing(WatchPanelColumn(of: home), into: $column)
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
    PanelCard(panel: panel, refreshing: refreshing.contains(key))
      .environment(\.panelRef, ref)
      .environment(\.panelKey, key)
      .transformEnvironment(\.panelContext) { $0.home = ref.home }
  }
}
