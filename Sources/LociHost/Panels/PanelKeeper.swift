import Foundation
import LociModel
import LociStore

/// The panels Loci keeps. Saving and removing a panel both go through here, one after the other, so a run
/// whose panel was removed cannot save it back. Refreshing them is the worker's: a refresh is a run.
actor PanelKeeper {
  let context: AgentContext
  private let worker: Worker
  private let scheduler: Scheduler

  static let stopped =
    "This refresh was stopped because the person removed the panel. Nothing was saved. Do not save it again "
    + "or under another name; reply in one line that the panel was removed."

  init(context: AgentContext, worker: Worker, scheduler: Scheduler) {
    self.context = context
    self.worker = worker
    self.scheduler = scheduler
  }

  func entries(of home: Home) -> [PanelEntry] {
    context.store.home(home).panels()
  }

  /// The panels being refreshed now.
  var refreshing: Set<PanelRef> {
    get async { await worker.refreshingPanels }
  }

  /// Writes the panel; a new one goes to the bottom of the column. From a refresh's session, only that
  /// refresh's panel, and only while it is still wanted. What Loci saves keeps what is the person's.
  func save(_ panel: Panel, in home: Home, by author: PanelItem.Author, from session: LocalSession?)
    async throws(HostError)
  {
    try await allow(PanelRef(panel.name, in: home), from: session)
    try keepsFeed(PanelRef(panel.name, in: home), from: session)
    let store = context.store.home(home)
    let saved: Panel
    switch author {
    case .you: saved = panel
    case .loci:
      let removed = store.panelState().removed(from: panel.name, now: context.environment.now())
      saved = try checked { () throws(PanelProblems) in
        try PanelMerge.loci(panel, onto: store.panel(named: panel.name)?.panel, removed: removed)
      }
    }
    let problems = PanelCheck.problems(in: saved)
    guard problems.isEmpty else { throw .invalidRequest(problems.map(\.description).joined(separator: "\n")) }
    let now = context.environment.now()
    try attempt {
      try store.savePanel(saved)
      _ = try store.changePanelState { state in
        if !state.order.contains(.panel(saved.name)) {
          let others = store.panels().map(\.name).filter { $0 != saved.name }
          let pinned = state.order.filter { if case .pinned = $0 { true } else { false } }
          state.order = PanelOrder.places(state.order, panels: others, pinned: pinned) + [.panel(saved.name)]
        }
        state.refreshed[saved.name] = now
      }
    }
    await context.follower.follow(context.panelChanges(for: saved.name, in: home))
  }

  /// Makes one edit on the panel as its file is now. Loci's edits keep what is the person's.
  func edit(_ edit: PanelEdit, of ref: PanelRef, by author: PanelItem.Author, from session: LocalSession?)
    async throws(HostError)
  {
    try await allow(ref, from: session)
    try keepsFeed(ref, from: session)
    let name = ref.name
    let store = context.store.home(ref.home)
    guard let current = store.panel(named: name)?.panel else { throw .notFound(name) }
    let edited = try checked { () throws(PanelProblems) in
      let made = author == .loci ? try PanelMerge.loci(edit, on: current) : edit
      let edited = try current.applying(made)
      let problems = PanelCheck.problems(in: edited)
      guard problems.isEmpty else { throw PanelProblems(all: problems) }
      return edited
    }
    let now = context.environment.now()
    try attempt {
      try store.savePanel(edited)
      if author == .you, case .remove(let id) = edit {
        _ = try store.changePanelState { $0.remember(removed: id, from: name, at: now) }
      }
    }
    await context.follower.follow(context.panelChanges(for: name, in: ref.home))
  }

  /// Keeps the person's take on a line of a panel's list.
  func mark(_ command: MarkPanelLine) async throws(HostError) {
    let store = context.store.home(command.ref.home)
    guard store.panel(named: command.panel) != nil else { throw .notFound(command.panel) }
    try attempt {
      _ = try store.changePanelState { state in
        var marks = state.marks[command.panel] ?? [:]
        marks[command.line] = command.mark.isEmpty ? nil : command.mark
        state.marks[command.panel] = marks.isEmpty ? nil : marks
      }
    }
    await context.follower.follow(context.panelChanges(for: command.panel, in: command.ref.home))
  }

  /// A run's session may touch only the panels it is for, and only while it runs.
  func allow(_ panel: PanelRef, from session: LocalSession?) async throws(HostError) {
    guard case .run(let run) = session else { return }
    switch await worker.permission(toSave: panel, from: run) {
    case .allowed: return
    case .stopped: throw .invalidRequest(Self.stopped)
    case .only(let panels) where panels.count == 1:
      throw .invalidRequest("This refresh is of \(panels[0]); it can save only that panel.")
    case .only(let panels):
      throw .invalidRequest("This run can save only these panels: \(panels.joined(separator: ", ")).")
    case .none: throw .invalidRequest("This run cannot save panels.")
    }
  }

  /// A panel that follows entries is written by the app from the picks of its runs: a run may not save or edit
  /// it, so what it shows is always the source's own titles, links and times.
  private func keepsFeed(_ panel: PanelRef, from session: LocalSession?) throws(HostError) {
    guard case .run = session, context.store.home(panel.home).panel(named: panel.name)?.panel?.feed != nil else {
      return
    }
    throw .invalidRequest(
      "\(panel.name) follows a source's entries; keep entries with loci panel pick, never save or edit it in a run.")
  }

  private func checked<Value>(_ body: () throws(PanelProblems) -> Value) throws(HostError) -> Value {
    do {
      return try body()
    } catch {
      throw .invalidRequest(error.all.map(\.description).joined(separator: "\n"))
    }
  }

  /// Deletes the panel's file and stops its refresh, if one is under way.
  func remove(_ ref: PanelRef) async throws(HostError) {
    let name = ref.name
    let store = context.store.home(ref.home)
    try attempt {
      try store.removePanel(named: name)
      _ = try store.changePanelState { state in
        state.order.removeAll { $0 == .panel(name) }
        state.refreshed[name] = nil
        state.marks[name] = nil
        state.removals[name] = nil
        state.paused.remove(name)
      }
    }
    var changes: Set<ContentChange> = [.panels(ref.home), .timers, .projects]
    if case .project(let id) = ref.home, let project = try? context.store.project(id), project.pinned.contains(name) {
      changes.insert(.panels(.chat))
      _ = try? await context.changeProject(id) { $0.with(pinned: $0.pinned.filter { $0 != name }) }
      _ = try? context.store.home(.chat).changePanelState { $0.order.removeAll { $0 == .pinned(id, name) } }
    }
    await worker.panelRemoved(ref)
    await context.follower.follow(changes)
  }

  /// Puts the panel ahead of everything else in the background, whether it is due or not.
  func refreshSoon(_ ref: PanelRef) async throws(HostError) {
    guard entries(of: ref.home).contains(where: { $0.name == ref.name && $0.panel != nil }) else {
      throw .notFound(ref.name)
    }
    await scheduler.ask(toRefresh: ref)
    await worker.consider()
  }
}
