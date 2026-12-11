import LociModel
import SwiftUI

/// Stable reference container for `TalkScreen` callbacks so parent re-renders never change its closure inputs.
@MainActor
final class TalkPageCallbacks {
  var attach: () -> Void = {}
  var opened: (WindowState) -> Void = { _ in }
  var failed: (HostError) -> Void = { _ in }

  func callAttach() { attach() }
  func callOpened(_ state: WindowState) { opened(state) }
  func callFailed(_ error: HostError) { failed(error) }
}

/// Non-observed bookkeeping for `CompanionPage` switches so settling a slide or rotating LRU recency never
/// re-evaluates its body or reorders `SlidingPages`.
@MainActor
final class CompanionSwitchMemory {
  var settledPage: SlidePage?
  var madeOrder: [Project.ID] = []

  func record(open: Project.ID?, alive: Set<Project.ID>?) -> [Project.ID] {
    madeOrder = KeptPages.projects(made: madeOrder, open: open, alive: alive)
    return madeOrder.sorted()
  }
}

extension NextUpActions {
  /// Builds the companion's deck actions against `host`, reporting notices and failures back to the page.
  @MainActor
  static func companion(
    host: any LociModel.Host, reduceMotion: Bool, startFlight: @escaping (NextUp) -> Void,
    land: @escaping (NextUp) -> Void, notice: @escaping (CompanionPage.Notice) -> Void,
    failed: @escaping (HostError) -> Void
  ) -> Self {
    Self(
      start: { card in if reduceMotion { land(card) } else { startFlight(card) } },
      set: { card, choice in
        Task {
          do throws(HostError) {
            let after = try await host.run(SetNextUp(card.id, choice, version: card.version))
            switch choice {
            case .decline: notice(.card(after, later: false))
            case .later: notice(.card(after, later: true))
            case .keep, .restore: break
            }
          } catch {
            failed(error)
          }
        }
      },
      approve: { card, step in
        Task {
          do throws(HostError) { _ = try await host.run(ApproveNextUp(card.id, version: card.version, step)) } catch {
            failed(error)
          }
        }
      },
      undo: { card, made in
        Task {
          do throws(HostError) {
            _ = try await host.run(UndoApproval(card.id, version: card.version, made: made.identifier))
          } catch {
            failed(error)
          }
        }
      })
  }
}

/// Equatable fingerprint of one slide page's inputs so `PageDeckStage` skips reassigning `rootView` on
/// untouched kept pages when turning between homes.
enum PageContentKey: Equatable {
  case home(
    home: Home, pinned: Set<String>, projectName: String?, projectsByID: [Project.ID: Project],
    columnPreferred: Bool, visitID: ObjectIdentifier)
  case newProject(hasDraft: Bool, hasParting: Bool, sent: Bool, columnPreferred: Bool, layout: TalkLayout)

  @MainActor
  static func forHome(
    _ pageHome: Home, projects: [Project.ID: Project], pinnedProjects: [Project.ID: Project],
    columnPreferred: Bool, visits: ConversationVisits
  ) -> Self {
    let project = pageHome.project.flatMap { projects[$0] }
    return .home(
      home: pageHome, pinned: Set(project?.pinned ?? []), projectName: project?.name,
      projectsByID: pageHome == .chat ? pinnedProjects : [:], columnPreferred: columnPreferred,
      visitID: ObjectIdentifier(visits.visit(for: pageHome)))
  }
}

/// Overlay carrying active next-up card flights and new-project seal flights without running during idle turns.
struct CompanionFlightOverlay: View {
  let flight: NextUp?
  let flightProject: Project?
  let launching: CompanionPage.Launching?
  let anchors: FlightAnchors
  let landCard: (NextUp) -> Void
  let landSeal: () -> Void

  var body: some View {
    ZStack {
      if let flight {
        if let from = anchors.cards[flight.id], let to = anchors.seals[flight.home] {
          CardFlight(card: flight, project: flightProject, from: from, to: to) { landCard(flight) }
        } else {
          Color.clear.onAppear { landCard(flight) }
        }
      }
      if let launching, !launching.landed, let to = anchors.newSeal {
        SealFlight(symbol: launching.symbol, from: launching.from, to: to) { landSeal() }
      }
    }
    .allowsHitTesting(false)
  }
}

/// Equatable wrapper around a kept home's `TalkScreen` so turning between homes leaves untouched pages out of
/// SwiftUI's diff and skips eager `TalkScreen` re-instantiation.
struct KeptTalkPage: View, Equatable {
  let home: Home
  let pinned: Set<String>
  let projectName: String?
  let projectsByID: [Project.ID: Project]
  let columnPreferredValue: Bool
  let columnPreferred: Binding<Bool>
  let visit: ConversationVisit
  let callbacks: TalkPageCallbacks

  nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
    lhs.home == rhs.home
      && lhs.pinned == rhs.pinned
      && lhs.projectName == rhs.projectName
      && lhs.projectsByID == rhs.projectsByID
      && lhs.columnPreferredValue == rhs.columnPreferredValue
      && lhs.visit === rhs.visit
      && lhs.callbacks === rhs.callbacks
  }

  var body: some View {
    TalkScreen(
      home: home, pinned: pinned, focusRequest: 0,
      attach: { callbacks.callAttach() }, opened: { callbacks.callOpened($0) },
      failed: { callbacks.callFailed($0) }, visit: visit, columnPreferred: columnPreferred
    )
    .environment(\.projectName, projectName)
    .environment(\.projectsByID, projectsByID)
  }
}

/// Maintains one `WatchNextUps(of: .chat)` subscription across all home switches and fans cards out into
/// `NextUpBoard`'s per-home slots without invalidating `CompanionPage` or unrelated kept pages.
struct NextUpSync: View {
  let board: NextUpBoard
  let projects: [Project.ID: Project]
  let flying: EntityID?
  let focused: EntityID?
  let actions: NextUpActions
  @State private var nextUps: Feed<[NextUp]>?

  var body: some View {
    Color.clear
      .frame(width: 0, height: 0)
      .allowsHitTesting(false)
      .accessibilityHidden(true)
      .subscribing(WatchNextUps(of: .chat), into: $nextUps)
      .onChange(of: nextUps?.value, initial: true) { sync() }
      .onChange(of: flying) { sync() }
      .onChange(of: focused) { sync() }
      .onChange(of: projects) { sync() }
  }

  private func sync() {
    guard let allCards = nextUps?.value else { return }
    let homes = Set([Home.chat] + projects.keys.map(Home.project) + allCards.map(\.home))
    var byHome: [Home: [NextUp]] = [:]
    for card in allCards { byHome[card.home, default: []].append(card) }
    for target in homes {
      let cards = target == .chat ? allCards : (byHome[target] ?? [])
      let targetFocused = focused.flatMap { id in cards.first { $0.id == id } }
      let shown = targetFocused.map { [$0] + cards.filter { $0.id != focused } } ?? cards
      let state = NextUpDeckState(
        cards: shown, projects: projects, flying: flying, focused: targetFocused?.id, actions: actions)
      board.update(state, for: target)
    }
    board.prune(keeping: homes)
  }
}
