import LociModel
import SwiftUI

/// What the project bar asks of the page around it.
struct ProjectBarActions {
  let open: (Home) -> Void
  let start: () -> Void
  let rename: (Project.ID, String) -> Void
  let reicon: (Project.ID, String) -> Void
  let pin: (Project.ID, String, Bool) -> Void
  let remember: (Project.ID, Bool) -> Void
  let archive: (Project.ID) -> Void
  let delete: (Project.ID) -> Void
}

/// Stable reference holder for `ProjectBarActions` so `ProjectTab` and bar buttons can conform to `Equatable`
/// and skip diffing untouched tabs on every home switch.
@MainActor
final class ProjectBarActionsBox {
  var current: ProjectBarActions?
}

/// The glass bar centred over the companion's page: the chat, each project's symbol, then `+` and `⌄`. The
/// open one expands smoothly to its name under a single gliding slider; excess projects fold into `⌄`.
struct ProjectBarView: View {
  let bar: ProjectBar
  let home: Home
  /// Width available to the bar before overflow projects fold into the list.
  var maxWidth: CGFloat = Size.projectBarWidest
  /// The blank seal of a new project not yet in the bar, while there is one.
  var newSeal: NewSeal?
  /// The symbols new projects' words suggested, worn faintly until they are named.
  var suggested: [Project.ID: String] = [:]
  /// How many next-up cards each seal caught; a new one stamps it.
  var stamps: [Home: Int] = [:]
  /// The pages under the bar as they slide, for the slider to follow fingers dragging them.
  var travel: PageTravel?
  let actions: ProjectBarActions
  @Environment(\.flightAnchors) private var flightAnchors
  @State private var building = false

  var body: some View {
    ProjectBarStage(
      bar: bar, home: home, maxWidth: maxWidth, newSeal: newSeal, suggested: suggested, stamps: stamps,
      travel: travel, actions: actions
    ) { active in
      building = active
    }
    .onGeometryChange(for: CGPoint.self) {
      $0.frame(in: .named(CompanionPage.space)).origin
    } action: { origin in
      flightAnchors?.barOrigin = origin
    }
    .preference(key: Building.self, value: building)
  }
}

/// Interactive pill rendered inside `ProjectBarStage`'s isolated `NSHostingView`.
struct ProjectBarContent: View {
  let state: ProjectBarState
  let actionsBox: ProjectBarActionsBox
  let onPillRect: (CGRect) -> Void
  @Environment(\.reducesMotion) private var reduceMotion
  @Environment(\.changesAllowed) private var changesAllowed
  @Environment(\.locale) private var locale
  @State private var listing = false
  @State private var settledInitial = false

  private var bar: ProjectBar { state.bar }
  private var home: Home { state.home }
  private var newSeal: NewSeal? { state.newSeal }
  private var suggested: [Project.ID: String] { state.suggested }
  private var stamps: [Home: Int] { state.stamps }
  private var drafting: Bool { newSeal != nil }

  private var plan: ProjectBarPlan {
    ProjectBarPlan.compute(
      projects: bar.projects, home: home, drafting: drafting, availableWidth: state.maxWidth,
      chatLabel: ProjectBarPlan.chatLabel(for: locale))
  }

  private var hiddenUnseen: Bool {
    plan.hidden.contains { bar.unseen.contains($0.id) }
  }

  var body: some View {
    let plan = self.plan
    return HStack(spacing: ProjectBarPlan.spacing) {
      chatTab
      barDivider
      ForEach(plan.visible, id: \.id) { project in
        let open = home == .project(project.id) && !drafting
        ProjectTab(
          bar: bar, project: project, open: open, unseen: !open && bar.unseen.contains(project.id),
          nameWidth: open ? plan.openNameWidth : 0, stamp: stamps[.project(project.id)] ?? 0,
          suggested: suggested[project.id], actionsBox: actionsBox
        )
        .equatable()
        .id(project.id)
        .transition(reduceMotion ? .identity : .opacity)
      }
      if let newSeal {
        TabPill(page: .newProject, open: true, action: {}) { _ in
          UnnamedSeal(project: nil, symbol: newSeal.landed ? newSeal.symbol : nil, working: newSeal.sent)
            .opacity(newSeal.sent && !newSeal.landed ? 0 : 1)
            .newSealAnchor()
        }
        .transition(reduceMotion ? .identity : .scale(scale: 0.4).combined(with: .opacity))
      }
      if drafting || !plan.visible.isEmpty {
        barDivider
      }
      BarIconButton(
        symbol: Symbols.add, help: LociCopy.string("projects.new", locale: locale), actionsBox: actionsBox
      )
      .equatable()
      .disabled(!changesAllowed || drafting)
      .opacity(drafting ? 0.45 : 1)
      UnfoldButton(
        overflow: plan.overflowCount, unseen: hiddenUnseen, help: LociCopy.string("projects.all", locale: locale)
      ) { listing.toggle() }
      .popover(isPresented: $listing, arrowEdge: .bottom) {
        if let actions = actionsBox.current {
          ProjectList(bar: bar, home: home, actions: actions) { chosen in
            listing = false
            actions.open(chosen)
          } start: {
            listing = false
            actions.start()
          }
        }
      }
    }
    .backgroundPreferenceValue(TabAnchors.self) { anchors in
      GeometryReader { proxy in
        BarSlider(
          tabs: anchors.mapValues { proxy[$0] }, open: drafting ? .newProject : .home(home),
          order: HomeSlide.order(of: bar), travel: state.travel)
      }
      .allowsHitTesting(false)
    }
    .padding(ProjectBarPlan.outerPadding)
    .glassEffect(.regular, in: Capsule(style: .circular))
    .overlay(Capsule(style: .circular).strokeBorder(Palette.lineStrong, lineWidth: Size.hairline))
    .onGeometryChange(for: CGRect.self) {
      $0.frame(in: .named(CompanionPage.space))
    } action: { rect in
      onPillRect(rect)
    }
    .animation(reduceMotion ? nil : Motion.pageTurn, value: home)
    .animation(reduceMotion || !settledInitial ? nil : Motion.slider, value: plan.visible.map(\.id))
    .animation(reduceMotion ? nil : Motion.newSeal, value: drafting)
    .onAppear { if !bar.projects.isEmpty { settledInitial = true } }
    .onChange(of: bar.projects.isEmpty) { _, empty in if !empty { settledInitial = true } }
  }

  private var barDivider: some View {
    Rectangle()
      .fill(Palette.lineStrong)
      .frame(width: Size.hairline, height: 16)
      .padding(.horizontal, 4)
  }

  private var chatTab: some View {
    let open = home == .chat && !drafting
    return TabPill(page: .home(.chat), open: open, action: { actionsBox.current?.open(.chat) }) { hovering in
      Text(verbatim: ProjectBarPlan.chatLabel(for: locale))
        .font(.system(size: 13.5, weight: open ? .semibold : .medium))
        .foregroundStyle(open || hovering ? Palette.ink : Palette.inkMuted)
        .lineLimit(1)
        .padding(.horizontal, 7)
        .keyframeAnimator(initialValue: 1.0, trigger: stamps[.chat] ?? 0) { label, scale in
          label.scaleEffect(scale)
        } keyframes: { _ in
          SpringKeyframe(1.3, duration: 0.16)
          SpringKeyframe(1.0, duration: 0.45, spring: .bouncy)
        }
    }
    .sealAnchor(.chat)
  }
}

private struct TabAnchors: PreferenceKey {
  static let defaultValue: [SlidePage: Anchor<CGRect>] = [:]

  static func reduce(value: inout [SlidePage: Anchor<CGRect>], nextValue: () -> [SlidePage: Anchor<CGRect>]) {
    value.merge(nextValue()) { _, next in next }
  }
}

/// The capsule under the open tab, drawn partway to the tab beside it while fingers drag the pages toward it.
private struct BarSlider: View {
  let tabs: [SlidePage: CGRect]
  let open: SlidePage
  let order: [Home]
  let travel: PageTravel?

  var body: some View {
    if let rect = HomeSlide.slider(over: tabs, open: open, pull: travel?.pull ?? 0, in: order) {
      Capsule(style: .circular)
        .fill(Palette.surface)
        .shadow(color: .black.opacity(0.14), radius: 1.5, y: 1)
        .overlay(Capsule(style: .circular).strokeBorder(Palette.lineStrong, lineWidth: Size.hairline))
        .frame(width: rect.width, height: rect.height)
        .offset(x: rect.minX, y: rect.minY)
    }
  }
}

/// One tab in the project bar: tells the slider where it is, and shows a quiet hover wash when not open.
struct TabPill<Face: View>: View {
  let page: SlidePage
  let open: Bool
  let action: () -> Void
  @ViewBuilder let face: (Bool) -> Face
  @State private var hovering = false

  var body: some View {
    Button(action: action) {
      face(hovering)
        .padding(.horizontal, 3)
        .frame(minWidth: ProjectBarPlan.sealTabWidth, minHeight: ProjectBarPlan.tabHeight)
        .background {
          Capsule(style: .circular)
            .fill(Palette.fill)
            .opacity(!open && hovering ? 1 : 0)
        }
        .contentShape(Capsule(style: .circular))
    }
    .buttonStyle(PressStyle(scale: 0.95))
    .onHover { hovering = $0 }
    .anchorPreference(key: TabAnchors.self, value: .bounds) { [page: $0] }
  }
}

private struct BarIconButton: View, Equatable {
  let symbol: String
  let help: String
  let actionsBox: ProjectBarActionsBox
  @State private var hovering = false

  nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
    lhs.symbol == rhs.symbol && lhs.help == rhs.help && lhs.actionsBox === rhs.actionsBox
  }

  var body: some View {
    Button {
      actionsBox.current?.start()
    } label: {
      Image(systemName: symbol)
        .font(.system(size: 12, weight: .semibold))
        .foregroundStyle(hovering ? Palette.ink : Palette.inkMuted)
        .frame(width: ProjectBarPlan.addButtonWidth, height: ProjectBarPlan.tabHeight)
        .background(Circle().fill(hovering ? Palette.fill : .clear))
        .contentShape(.circle)
    }
    .buttonStyle(PressStyle(scale: 0.92))
    .onHover { hovering = $0 }
    .help(Text(verbatim: help))
  }
}

/// Opens the full project list; shows a compact count and amber dot when overflow projects are folded off the bar.
private struct UnfoldButton: View {
  let overflow: Int
  let unseen: Bool
  let help: String
  let action: () -> Void
  @State private var hovering = false

  var body: some View {
    Button(action: action) {
      HStack(spacing: 3) {
        if overflow > 0 {
          Text(verbatim: "+\(overflow)")
            .font(.system(size: 11, weight: .semibold).monospacedDigit())
        }
        Image(systemName: Symbols.unfold)
          .font(.system(size: overflow > 0 ? 10.5 : 12, weight: .semibold))
      }
      .foregroundStyle(hovering ? Palette.ink : Palette.inkMuted)
      .padding(.horizontal, overflow > 0 ? 7 : 0)
      .frame(
        minWidth: overflow > 0 ? nil : ProjectBarPlan.unfoldButtonWidth,
        minHeight: ProjectBarPlan.tabHeight
      )
      .frame(height: ProjectBarPlan.tabHeight)
      .background(Capsule(style: .circular).fill(hovering ? Palette.fill : .clear))
      .overlay(alignment: .topTrailing) {
        if unseen {
          Circle()
            .fill(Palette.accent)
            .frame(width: 5.5, height: 5.5)
            .offset(x: -3, y: 4)
        }
      }
      .contentShape(Capsule(style: .circular))
    }
    .buttonStyle(PressStyle(scale: 0.92))
    .onHover { hovering = $0 }
    .help(Text(verbatim: help))
  }
}

/// A new project's seal before it is in the bar: blank while the words are written, then circled while they
/// are on their way, wearing the symbol they suggested once the large seal has flown into it.
struct NewSeal: Equatable {
  var sent = false
  var landed = false
  var symbol: String?
}

/// An amber light circling a shape while the companion sets up a new project.
struct TurningRing<Ring: InsettableShape>: View {
  let shape: Ring
  var cornerRadius: CGFloat = 9
  @Environment(\.reducesMotion) private var reduceMotion

  var body: some View {
    Group {
      if reduceMotion {
        shape
          .strokeBorder(AngularGradient(stops: Self.stops, center: .center, angle: .degrees(50.4)), lineWidth: 1.6)
      } else {
        SpinningConicBorder(
          cornerRadius: cornerRadius, lineWidth: 1.6, period: Self.period, colors: Self.colors,
          locations: Self.locations
        )
        .mask { shape.strokeBorder(lineWidth: 1.6) }
      }
    }
    .allowsHitTesting(false)
  }

  static var period: Double { 1.5 }

  private static var colors: [Color] { [.clear, .clear, Palette.accent, .clear] }
  private static var locations: [CGFloat] { [0, 0.55, 0.85, 1] }
  private static var stops: [Gradient.Stop] { zip(colors, locations).map { .init(color: $0, location: $1) } }
}

/// A faint warm light just under the bar while a project is being made: a little wider than the bar, fading out
/// before it reaches the conversation.
struct WarmLight: View {
  let on: Bool
  @Environment(\.reducesMotion) private var reduceMotion

  var body: some View {
    Group {
      if on {
        GeometryReader { proxy in
          Ellipse()
            .fill(EllipticalGradient(colors: [Palette.glow, Palette.glow.opacity(0)], center: .center))
            .frame(width: proxy.size.width * 1.3, height: Self.height)
            .phaseAnimator(!reduceMotion ? [1.0, 1.08] : [1.0]) { light, spread in
              light.scaleEffect(x: spread, y: 1)
            } animation: { _ in
              .easeInOut(duration: 1.6)
            }
            .position(x: proxy.size.width / 2, y: proxy.size.height / 2 + Self.drop)
        }
        .transition(.opacity)
      }
    }
    .animation(reduceMotion ? nil : .easeInOut(duration: 1.2), value: on)
    .allowsHitTesting(false)
  }

  static let height: CGFloat = 120
  /// How far below the bar's middle the light's middle sits.
  static let drop: CGFloat = 30
}
