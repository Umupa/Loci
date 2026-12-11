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
  var focusedPage: SlidePage?
  var madeOrder: [Project.ID] = []
  var projectsVersion = 0
  var pinnedVersion = 0

  func record(open: Project.ID?, alive: Set<Project.ID>?) -> [Project.ID] {
    madeOrder = KeptPages.projects(made: madeOrder, open: open, alive: alive)
    return madeOrder.sorted()
  }

  func projectMaps(from bar: ProjectBar) -> (all: [Project.ID: Project], pinned: [Project.ID: Project]) {
    let all = bar.projects + bar.archived
    let projects = Dictionary(all.map { ($0.id, $0) }) { first, _ in first }
    let pinned = Dictionary(
      all.filter { !$0.pinned.isEmpty }.map { ($0.id, $0.with(seen: .some(nil))) },
      uniquingKeysWith: { first, _ in first })
    return (projects, pinned)
  }

  static func send<C: Command>(
    _ command: C, on host: any LociModel.Host, failed: @escaping (HostError) -> Void
  ) {
    Task {
      do throws(HostError) { _ = try await host.run(command) } catch { failed(error) }
    }
  }
}

extension ProjectBarActions {
  /// Builds the companion bar's project actions against `host`, delegating local navigation and notices.
  @MainActor
  static func companion(
    host: any LociModel.Host, changesAllowed: Bool, open: @escaping (Home) -> Void, start: @escaping () -> Void,
    archive: @escaping (Project.ID) -> Void, delete: @escaping (Project.ID) -> Void,
    failed: @escaping (HostError) -> Void
  ) -> Self {
    func dispatch<C: Command>(_ command: C) {
      guard changesAllowed else { return }
      Task {
        do throws(HostError) { _ = try await host.run(command) } catch { failed(error) }
      }
    }
    return Self(
      open: open, start: start,
      rename: { id, name in dispatch(RenameProject(id, to: name)) },
      reicon: { id, icon in dispatch(SetProjectIcon(id, icon: icon)) },
      pin: { id, panel, pinned in dispatch(PinPanel(panel, of: id, pinned: pinned)) },
      remember: { id, remembered in dispatch(SetProjectRemembered(id, remembered: remembered)) },
      archive: archive, delete: delete)
  }
}

extension CompanionPage.Notice {
  /// Reverses the action described by this notice when changes are allowed on the active host.
  @MainActor
  func undo(on host: any LociModel.Host, changesAllowed: Bool, failed: @escaping (HostError) -> Void) {
    guard changesAllowed else { return }
    Task {
      do throws(HostError) {
        switch self {
        case .archived(let id, _): _ = try await host.run(ArchiveProject(id, archived: false))
        case .deleted: _ = try await host.run(RestoreDeletedProject())
        case .card(let card, _, _): _ = try await host.run(SetNextUp(card.id, .restore, version: card.version))
        }
      } catch {
        failed(error)
      }
    }
  }
}

extension NextUpActions {
  /// Builds the companion's deck actions against `host`, going quiet while changes are disallowed offline.
  @MainActor
  static func companion(
    host: any LociModel.Host, changesAllowed: Bool, reduceMotion: Bool, startFlight: @escaping (NextUp) -> Void,
    land: @escaping (NextUp) -> Void, notice: @escaping (CompanionPage.Notice) -> Void,
    failed: @escaping (HostError) -> Void
  ) -> Self {
    Self(
      start: { card in if reduceMotion { land(card) } else { startFlight(card) } },
      set: { card, choice in
        guard changesAllowed else { return }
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
        guard changesAllowed else { return }
        Task {
          do throws(HostError) { _ = try await host.run(ApproveNextUp(card.id, version: card.version, step)) } catch {
            failed(error)
          }
        }
      },
      undo: { card, made in
        guard changesAllowed else { return }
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
    home: Home, pinned: [String], projectName: String?, pinnedVersion: Int,
    columnPreferred: Bool, visitID: ObjectIdentifier)
  case newProject(hasDraft: Bool, hasParting: Bool, sent: Bool, columnPreferred: Bool, layout: TalkLayout)

  @MainActor
  static func forHome(
    _ pageHome: Home, projects: [Project.ID: Project], pinnedVersion: Int,
    columnPreferred: Bool, visits: ConversationVisits
  ) -> Self {
    let project = pageHome.project.flatMap { projects[$0] }
    return .home(
      home: pageHome, pinned: project?.pinned ?? [], projectName: project?.name,
      pinnedVersion: pageHome == .chat ? pinnedVersion : 0, columnPreferred: columnPreferred,
      visitID: ObjectIdentifier(visits.visit(for: pageHome)))
  }
}

/// Overlay carrying active next-up card flights and new-project seal flights without running during idle turns.
struct CompanionFlightOverlay: View {
  let flight: NextUp?
  let flightHome: Home
  let flightProject: Project?
  let launching: CompanionPage.Launching?
  let anchors: FlightAnchors
  let landCard: (NextUp) -> Void
  let landSeal: () -> Void

  var body: some View {
    ZStack {
      if let flight {
        if let from = anchors.cardFrame(flight.id, in: flightHome), let to = anchors.sealFrame(for: flight.home) {
          CardFlight(card: flight, project: flightProject, from: from, to: to) { landCard(flight) }
        } else {
          Color.clear.onAppear { landCard(flight) }
        }
      }
      if let launching, !launching.landed, let to = anchors.newSealFrame {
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

/// Stable reference holder for `NextUpActions` so `NextUpSync` conforms to `Equatable` and skips diffing on
/// every home switch.
@MainActor
final class NextUpActionsBox {
  var current = NextUpActions(start: { _ in }, set: { _, _ in }, approve: { _, _ in }, undo: { _, _ in })
}

/// Maintains one `WatchNextUps(of: .chat)` subscription across all home switches and fans cards out into
/// `NextUpBoard`'s per-home slots without invalidating `CompanionPage` or unrelated kept pages.
struct NextUpSync: View, Equatable {
  let board: NextUpBoard
  let projects: [Project.ID: Project]
  let projectsVersion: Int
  let flying: EntityID?
  let focused: EntityID?
  let actionsBox: NextUpActionsBox
  @State private var nextUps: Feed<[NextUp]>?

  nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
    lhs.board === rhs.board
      && lhs.projectsVersion == rhs.projectsVersion
      && lhs.flying == rhs.flying
      && lhs.focused == rhs.focused
      && lhs.actionsBox === rhs.actionsBox
  }

  var body: some View {
    Color.clear
      .frame(width: 0, height: 0)
      .allowsHitTesting(false)
      .accessibilityHidden(true)
      .subscribing(WatchNextUps(of: .chat), into: $nextUps)
      .onChange(of: nextUps?.value, initial: true) { sync() }
      .onChange(of: flying) { sync() }
      .onChange(of: focused) { sync() }
      .onChange(of: projectsVersion) { sync() }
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
        cards: shown, projects: projects, flying: flying, focused: targetFocused?.id, actions: actionsBox.current)
      board.update(state, for: target)
    }
    board.prune(keeping: homes)
  }
}
