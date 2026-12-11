import AppKit
import LociModel
import Observation
import SwiftUI

/// Observable inputs delivered directly into `ProjectBarStage`'s isolated `NSHostingView` so home switches
/// update the glass bar without running hover hit-testing or layout over `PageDeckStage`.
@MainActor
@Observable
final class ProjectBarState {
  var bar: ProjectBar
  var home: Home
  var maxWidth: CGFloat
  var newSeal: NewSeal?
  var suggested: [Project.ID: String]
  var stamps: [Home: Int]
  var travel: PageTravel?

  init(
    bar: ProjectBar, home: Home, maxWidth: CGFloat, newSeal: NewSeal?, suggested: [Project.ID: String],
    stamps: [Home: Int], travel: PageTravel?
  ) {
    self.bar = bar
    self.home = home
    self.maxWidth = maxWidth
    self.newSeal = newSeal
    self.suggested = suggested
    self.stamps = stamps
    self.travel = travel
  }

  func update(
    bar: ProjectBar, home: Home, maxWidth: CGFloat, newSeal: NewSeal?, suggested: [Project.ID: String],
    stamps: [Home: Int], travel: PageTravel?
  ) {
    if self.bar != bar { self.bar = bar }
    if self.home != home { self.home = home }
    if abs(self.maxWidth - maxWidth) > 0.5 { self.maxWidth = maxWidth }
    if self.newSeal != newSeal { self.newSeal = newSeal }
    if self.suggested != suggested { self.suggested = suggested }
    if self.stamps != stamps { self.stamps = stamps }
    if self.travel !== travel { self.travel = travel }
  }
}

/// Hosts `ProjectBarView`'s interactive pill inside its own compact AppKit `NSHostingView` sitting above
/// `PageDeckView`, so bar clicks and hover updates never hit-test or relayout the companion page below.
struct ProjectBarStage: NSViewRepresentable {
  let bar: ProjectBar
  let home: Home
  let maxWidth: CGFloat
  let newSeal: NewSeal?
  let suggested: [Project.ID: String]
  let stamps: [Home: Int]
  let travel: PageTravel?
  let actions: ProjectBarActions
  let onBuilding: (Bool) -> Void

  func sizeThatFits(_ proposal: ProposedViewSize, nsView: ProjectBarStageView, context: Context) -> CGSize? {
    let limit = min(Size.projectBarWidest, maxWidth)
    let width = min(proposal.width ?? limit, limit)
    return CGSize(width: max(width, 1), height: ProjectBarPlan.tabHeight + ProjectBarPlan.outerPadding * 2)
  }

  func makeNSView(context: Context) -> ProjectBarStageView {
    let state = ProjectBarState(
      bar: bar, home: home, maxWidth: maxWidth, newSeal: newSeal, suggested: suggested, stamps: stamps,
      travel: travel)
    let actionsBox = ProjectBarActionsBox()
    actionsBox.current = actions
    return ProjectBarStageView(
      state: state, actionsBox: actionsBox, environment: context.environment,
      envKey: PageEnvironmentKey(context.environment), onBuilding: onBuilding)
  }

  func updateNSView(_ view: ProjectBarStageView, context: Context) {
    view.sync(
      bar: bar, home: home, maxWidth: maxWidth, newSeal: newSeal, suggested: suggested, stamps: stamps,
      travel: travel, actions: actions, environment: context.environment,
      envKey: PageEnvironmentKey(context.environment), onBuilding: onBuilding)
  }
}

private struct HostedProjectBar: View {
  let state: ProjectBarState
  let actionsBox: ProjectBarActionsBox
  let environment: EnvironmentValues
  let onPillRect: (CGRect) -> Void
  let onBuilding: (Bool) -> Void

  var body: some View {
    ProjectBarContent(state: state, actionsBox: actionsBox, onPillRect: onPillRect)
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .coordinateSpace(.named(CompanionPage.space))
      .onPreferenceChange(Building.self, perform: onBuilding)
      .environment(\.self, environment)
  }
}

final class ProjectBarStageView: NSView {
  private let state: ProjectBarState
  private let actionsBox: ProjectBarActionsBox
  private let host: NSHostingView<HostedProjectBar>
  private var envKey: PageEnvironmentKey
  private var onBuilding: (Bool) -> Void
  private var pillRect = CGRect.zero
  private var lastBuilding = false

  init(
    state: ProjectBarState, actionsBox: ProjectBarActionsBox, environment: EnvironmentValues,
    envKey: PageEnvironmentKey, onBuilding: @escaping (Bool) -> Void
  ) {
    self.state = state
    self.actionsBox = actionsBox
    self.envKey = envKey
    self.onBuilding = onBuilding
    let placeholder = HostedProjectBar(
      state: state, actionsBox: actionsBox, environment: environment, onPillRect: { _ in }, onBuilding: { _ in })
    self.host = NSHostingView(rootView: placeholder)
    super.init(frame: .zero)
    wantsLayer = true
    host.sizingOptions = []
    host.wantsLayer = true
    host.autoresizingMask = [.width, .height]
    host.rootView = makeRoot(environment: environment)
    addSubview(host)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { nil }

  override var isFlipped: Bool { true }

  override func layout() {
    super.layout()
    if host.frame != bounds { host.frame = bounds }
  }

  override func hitTest(_ point: NSPoint) -> NSView? {
    let local = convert(point, from: superview)
    guard bounds.contains(local), pillRect.isEmpty || pillRect.contains(local) else { return nil }
    return host.hitTest(local)
  }

  func sync(
    bar: ProjectBar, home: Home, maxWidth: CGFloat, newSeal: NewSeal?, suggested: [Project.ID: String],
    stamps: [Home: Int], travel: PageTravel?, actions: ProjectBarActions, environment: EnvironmentValues,
    envKey: PageEnvironmentKey, onBuilding: @escaping (Bool) -> Void
  ) {
    self.onBuilding = onBuilding
    actionsBox.current = actions
    state.update(
      bar: bar, home: home, maxWidth: maxWidth, newSeal: newSeal, suggested: suggested, stamps: stamps,
      travel: travel)
    if self.envKey != envKey {
      self.envKey = envKey
      host.rootView = makeRoot(environment: environment)
    }
  }

  private func makeRoot(environment: EnvironmentValues) -> HostedProjectBar {
    HostedProjectBar(
      state: state, actionsBox: actionsBox, environment: environment,
      onPillRect: { [weak self] rect in self?.pillRect = rect },
      onBuilding: { [weak self] building in
        guard let self, self.lastBuilding != building else { return }
        self.lastBuilding = building
        self.onBuilding(building)
      })
  }
}
