import LociModel
import SwiftUI

/// The companion's page: who it is in the top-left corner, and the project bar over the chat or the project it
/// has open, or over a new project's page. The open one is remembered for the Mac. A next-up card started from
/// the deck flies into its seal, and its project opens; so does a new project's large seal once its words are
/// sent.
struct CompanionPage: View {
  @Environment(\.host) private var host
  @Environment(\.reducesMotion) private var reduceMotion
  @Environment(\.changesAllowed) private var changesAllowed
  @Environment(\.cardDelivery) private var cardDelivery
  @Environment(\.machineChoice) private var machineChoice
  @Environment(\.documents) private var documents
  @Environment(\.runtimeCatalog) private var sharedRuntimeCatalog
  /// Changes each time the chat itself should come to the front, from whichever project was open.
  var chatRequest = 0
  let focusRequest: Int
  let attach: () -> Void
  let opened: (WindowState) -> Void
  let failed: (HostError) -> Void
  @Binding var columnPreferred: Bool
  let memory: WindowMemory
  let visits: ConversationVisits
  /// Opens on a new project's page, for a snapshot.
  var opening: NewProjectDraft?
  @State private var project: Project.ID?
  @State private var recalled = false
  @State private var bar: Feed<ProjectBar>?
  @State private var draft: NewProjectDraft?
  /// A new project's page put away, still sliding out.
  @State private var parting: NewProjectDraft?
  /// The project last made from a new project's page, which takes that page's place.
  @State private var handed: Project.ID?
  /// Counts the times the page in front was put there at once instead of turned to.
  @State private var jumps = 0
  @State private var launching: Launching?
  @State private var sealFrame = CGRect.zero
  /// The symbols new projects' words suggested, worn faintly until they are named.
  @State private var suggested: [Project.ID: String] = [:]
  @State private var notice: Notice?
  @State private var focusedCard: EntityID?
  @State private var flight: NextUp?
  /// How many cards each seal caught, to stamp it once more.
  @State private var stamps: [Home: Int] = [:]
  /// Routes keyboard focus directly to each home's `Composer` without invalidating kept pages.
  @State private var focusHub = FocusHub()
  /// Non-observed frames of cards and seals for launch flights.
  @State private var flightAnchors = FlightAnchors()
  /// Stable callback reference passed into `KeptTalkPage` so switches skip diffing kept pages.
  @State private var pageCallbacks = TalkPageCallbacks()
  /// Stable sorted set of kept projects so LRU recency rotations never reorder `SlidingPages`.
  @State private var keptProjectIDs: [Project.ID] = []
  /// Fallback runtime catalog when `CompanionPage` is hosted outside `MachineWindow`.
  @State private var ownedRuntimeCatalog = RuntimeCatalog()
  @State private var pageWidth: CGFloat = 0
  @State private var homeSwitch = HomeSwitch.logged()
  @State private var travel = PageTravel()
  @State private var switchMemory = CompanionSwitchMemory()
  @State private var nextUpBoard = NextUpBoard()
  @State private var nextUpActionsBox = NextUpActionsBox()
  @State private var cachedProjectsMap: [Project.ID: Project] = [:]
  @State private var pinnedProjectsMap: [Project.ID: Project] = [:]
  /// The chat's layout, for the layout button over a new project's field.
  @AppStorage(TalkLayout.key) private var storedLayout = Data()
  @State private var cachedChatLayout: TalkLayout = .standard

  /// Where things on the page are, for a seal to fly between them.
  nonisolated static let space = "companion"

  private var home: Home { project.map(Home.project) ?? .chat }

  private var chatLayout: Binding<TalkLayout> {
    Binding(
      get: { cachedChatLayout },
      set: { next in
        cachedChatLayout = next
        if let encoded = try? JSONEncoder().encode(next) { storedLayout = encoded }
      })
  }
  private var shownBar: ProjectBar { bar?.value ?? ProjectBar(projects: []) }

  var body: some View {
    pageCallbacks.attach = attach
    pageCallbacks.opened = opened
    pageCallbacks.failed = failed
    nextUpActionsBox.current = nextUpActions
    return
      syncedContent
      .onChange(of: focusRequest) { if let shownHome { focusHub.request(for: shownHome) } }
      .onChange(of: chatRequest) { actions.open(.chat) }
      .onAppear { recall() }
      .onChange(of: project) {
        memory.rememberProject(project)
        syncKeptProjects()
      }
      .onChange(of: bar?.value, initial: true) { refreshBar() }
      .onChange(of: cardDelivery?.waiting, initial: true) { openNotifiedCard() }
      .task(id: notice) {
        guard let shown = notice else { return }
        try? await Task.sleep(for: .seconds(6))
        if !Task.isCancelled, notice == shown { notice = nil }
      }
  }

  private var syncedContent: some View {
    content
      .background {
        NextUpSync(
          board: nextUpBoard, projects: cachedProjectsMap, projectsVersion: switchMemory.projectsVersion,
          flying: flight?.id, focused: focusedCard, actionsBox: nextUpActionsBox
        )
        .equatable()
      }
      .subscribing(WatchProjects(), into: $bar)
      .onChange(of: home) { timing?.shown(home) }
      .onDisappear {
        timing?.left()
        ownedRuntimeCatalog.stop()
      }
      .environment(\.homeSwitch, timing)
      .environment(\.nextUpBoard, nextUpBoard)
      .environment(\.focusHub, focusHub)
      .environment(\.flightAnchors, flightAnchors)
      .environment(\.runtimeCatalog, sharedRuntimeCatalog ?? ownedRuntimeCatalog)
      .onChange(of: storedLayout, initial: true) { _, data in
        cachedChatLayout = (try? JSONDecoder().decode(TalkLayout.self, from: data)) ?? .standard
      }
  }

  private func recall() {
    guard !recalled else { return }
    recalled = true
    project = cardDelivery?.waiting.map { $0.home.project } ?? memory.recallProject()
    if let opening { draft = opening }
    jumps += 1
  }

  private func refreshBar() {
    let maps = switchMemory.projectMaps(from: shownBar)
    if cachedProjectsMap != maps.all {
      cachedProjectsMap = maps.all
      switchMemory.projectsVersion += 1
    }
    if pinnedProjectsMap != maps.pinned {
      pinnedProjectsMap = maps.pinned
      switchMemory.pinnedVersion += 1
    }
    settle()
    syncKeptProjects()
    openNotifiedCard()
  }

  private var content: some View {
    ZStack(alignment: .top) {
      SlidingPages(
        front: draft == nil ? .home(home) : .newProject, order: HomeSlide.order(of: shownBar), kept: keptProjects,
        newProject: (draft ?? parting) != nil, handed: handed, jump: jumps, swipes: documents?.shown == nil,
        travel: travel, open: { open($0, made: true) }, onLeave: { switchMemory.focusedPage = nil },
        settled: arrived, contentKey: pageKey
      ) { page in
        switch page {
        case .home(let pageHome): talk(pageHome)
        case .newProject: newProjectPage
        }
      }
      CompanionBar(
        bar: shownBar, home: home, pageWidth: pageWidth, newSeal: newSeal, suggested: suggested, stamps: stamps,
        travel: travel, actions: actions)
    }
    .coordinateSpace(.named(Self.space))
    .onExitCommand { if draft != nil, launching == nil { leaveDraft() } }
    .onGeometryChange(for: CGFloat.self) {
      $0.size.width
    } action: {
      pageWidth = $0
    }
    .overlay {
      CompanionFlightOverlay(
        flight: flight, flightHome: home, flightProject: flight.flatMap { project(of: $0) }, launching: launching,
        anchors: flightAnchors, landCard: { land($0) }
      ) {
        self.launching?.landed = true
        settle()
      }
    }
    .overlay(alignment: .bottom) {
      if let notice {
        DeletedNotice(words: notice.words) {
          self.notice = nil
          notice.undo(on: host, changesAllowed: changesAllowed, failed: failed)
        }
        .changesData()
        .padding(.bottom, 84)
        .transition(.move(edge: .bottom).combined(with: .opacity))
      }
    }
    .animation(reduceMotion ? nil : Motion.standard, value: notice)
  }

  private func pageKey(_ page: SlidePage) -> PageContentKey {
    switch page {
    case .home(let pageHome):
      PageContentKey.forHome(
        pageHome, projects: cachedProjectsMap, pinnedVersion: switchMemory.pinnedVersion,
        columnPreferred: columnPreferred, visits: visits)
    case .newProject:
      .newProject(
        hasDraft: draft != nil, hasParting: parting != nil, sent: launching != nil,
        columnPreferred: columnPreferred, layout: cachedChatLayout)
    }
  }

  /// A home's conversation and panels. The chat's page and those of the last projects opened stay made while
  /// another home shows, so going back to one shows it as it was instead of making it again. Because every input
  /// to `KeptTalkPage` is independent of which home shows, turning between them skips evaluating kept pages.
  private func talk(_ pageHome: Home) -> some View {
    let project = pageHome.project.flatMap { cachedProjectsMap[$0] }
    return KeptTalkPage(
      home: pageHome, pinned: Set(project?.pinned ?? []), projectName: project?.name,
      projectsByID: pageHome == .chat ? pinnedProjectsMap : [:],
      columnPreferredValue: columnPreferred, columnPreferred: $columnPreferred,
      visit: visits.visit(for: pageHome), callbacks: pageCallbacks
    )
    .equatable()
  }

  /// A new project's page, in front or sliding out.
  @ViewBuilder private var newProjectPage: some View {
    if let shown = draft ?? parting {
      NewProjectPage(
        draft: Binding(get: { draft ?? shown }, set: { if draft != nil { draft = $0 } }), sent: launching != nil,
        attach: attach, send: launch, sealFrame: { sealFrame = $0 }
      )
      .padding(.top, Size.projectBarRoom)
      .padding(.horizontal, Spacing.m)
      .overlay(alignment: .topTrailing) {
        CornerButtons(layout: chatLayout, panelsShown: $columnPreferred)
      }
      .onExitCommand { if launching == nil { leaveDraft() } }
      .allowsHitTesting(draft != nil)
      .transition(.opacity)
    }
  }

  /// A slide has come to rest on `page`: a new project's page put away is gone, and a home newly in front takes
  /// the keyboard and has what is new in it seen. Both wait for the slide, so it carries nothing else.
  private func arrived(_ page: SlidePage) {
    if draft == nil, parting != nil { parting = nil }
    let pageChanged = page != switchMemory.settledPage
    if pageChanged { switchMemory.settledPage = page }
    let needsFocus = page != switchMemory.focusedPage
    if needsFocus { switchMemory.focusedPage = page }
    guard let home = page.home else { return }
    if needsFocus {
      Task {
        guard switchMemory.focusedPage == page else { return }
        focusHub.request(for: home)
      }
    }
    if pageChanged, let id = home.project, shownBar.unseen.contains(id) { send(SeeProject(id)) }
  }

  /// The home whose page is in front; `nil` while a new project's page covers them.
  private var shownHome: Home? { draft == nil ? home : nil }

  private var newSeal: NewSeal? {
    guard draft != nil else { return nil }
    return NewSeal(sent: launching != nil, landed: launching?.landed ?? false, symbol: launching?.symbol)
  }

  private var keptProjects: [Project.ID] {
    guard let project, !keptProjectIDs.contains(project) else { return keptProjectIDs }
    return (keptProjectIDs + [project]).sorted()
  }

  private func syncKeptProjects() {
    let stable = switchMemory.record(open: project, alive: bar == nil ? nil : Set(cachedProjectsMap.keys))
    if keptProjectIDs != stable { keptProjectIDs = stable }
  }

  /// A new project opens once its seal has landed and it is in the bar; a project gone elsewhere leaves the
  /// chat open; what the open project says new is seen.
  private func settle() {
    guard let value = bar?.value else { return }
    if let launching, launching.landed, let id = launching.project, value.projects.contains(where: { $0.id == id }) {
      if let symbol = launching.symbol { suggested[id] = symbol }
      turn(to: .project(id))
      handed = id
      self.launching = nil
      draft = nil
      project = id
    }
    if let project, !(value.projects + value.archived).contains(where: { $0.id == project }) { self.project = nil }
    if let project, value.unseen.contains(project) { send(SeeProject(project)) }
  }

  private var actions: ProjectBarActions {
    .companion(
      host: host, changesAllowed: changesAllowed, open: { open($0) },
      start: {
        timing?.left()
        switchMemory.focusedPage = nil
        handed = nil
        parting = nil
        draft = NewProjectDraft()
      },
      archive: { id in
        if project == id { project = nil }
        send(ArchiveProject(id, archived: true))
        notice = .archived(id)
      },
      delete: { id in
        if project == id { project = nil }
        send(DeleteProject(id))
        notice = .deleted()
      },
      failed: failed)
  }

  /// Turns are timed on this Mac only; another Mac's would include the network.
  private var timing: HomeSwitch? { machineChoice?.link == nil ? homeSwitch : nil }

  /// Opens `chosen`, its page already `made` when a swipe brought it into view.
  private func open(_ chosen: Home, made: Bool = false) {
    turn(to: chosen, made: made)
    leaveDraft()
    if case .project(let id) = chosen, shownBar.archived.contains(where: { $0.id == id }) {
      send(ArchiveProject(id, archived: false))
    }
    project = chosen.project
    travel.head(to: .home(chosen))
  }

  /// Times the turn when the page will change: to another home, or to the one a new project's field covers.
  private func turn(to chosen: Home, made: Bool = false) {
    guard chosen != home || draft != nil else { return }
    switchMemory.focusedPage = nil
    focusedCard = nil
    timing?.turned(to: chosen, kept: made || (chosen.project.map(switchMemory.madeOrder.contains) ?? true))
  }

  /// Sends a new project's words: its seal flies into the bar while the project is made.
  private func launch() {
    guard let draft, launching == nil else { return }
    launching = Launching(symbol: draft.symbol, from: sealFrame, landed: reduceMotion)
    Task {
      do throws(HostError) {
        launching?.project = try await host.run(StartProject(draft.words, icon: draft.chosenIcon)).id
        settle()
      } catch {
        launching = nil
        failed(error)
      }
    }
  }

  /// Puts a new project's page away; words already sent go on making their project.
  private func leaveDraft() {
    if draft != nil { parting = draft }
    draft = nil
    launching = nil
  }

  private func openNotifiedCard() {
    guard let route = cardDelivery?.waiting, bar?.value != nil else { return }
    leaveDraft()
    if route.home.project.map({ cachedProjectsMap[$0] != nil }) ?? true {
      turn(to: route.home)
      project = route.home.project
      focusedCard = route.card
    }
    cardDelivery?.waiting = nil
  }

  private var nextUpActions: NextUpActions {
    .companion(
      host: host, changesAllowed: changesAllowed, reduceMotion: reduceMotion, startFlight: { flight = $0 },
      land: { land($0) }, notice: { notice = $0 }, failed: failed)
  }

  private func project(of card: NextUp) -> Project? { card.home.project.flatMap { cachedProjectsMap[$0] } }

  /// The card is in its seal: the seal takes it, its home opens, and its question is said there.
  private func land(_ card: NextUp) {
    flight = nil
    turn(to: card.home)
    if !reduceMotion { stamps[card.home, default: 0] += 1 }
    leaveDraft()
    project = card.home.project
    if let id = card.home.project { send(SeeProject(id)) }
    send(StartNextUp(card.id, version: card.version))
  }

  private func send<C: Command>(_ command: C) {
    CompanionSwitchMemory.send(command, on: host, failed: failed)
  }
}
