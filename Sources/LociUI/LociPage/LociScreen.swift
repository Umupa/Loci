import LociModel
import SwiftUI

/// The tabs of the companion's home page: its own, then its settings.
enum LociTab: String, CaseIterable, Hashable {
  case soul, memory, watch, diary, models, timers, connectors, usage

  static let groups: [[LociTab]] = [[.soul, .memory, .watch, .diary], [.models, .timers, .connectors, .usage]]

  /// Where the tab last looked at is kept.
  static let key = "companionTab"

  /// The tab a page opened at one shows, or else the one last looked at, or Soul.
  static func opening(asked: LociTab?, remembered: String) -> LociTab {
    asked ?? LociTab(rawValue: remembered) ?? .soul
  }

  var title: LocalizedStringResource {
    switch self {
    case .soul: .loci("loci.soul")
    case .memory: .loci("loci.memory")
    case .watch: .loci("loci.watch")
    case .diary: .loci("loci.diary")
    case .models: .loci("loci.models")
    case .timers: .loci("loci.timers")
    case .connectors: .loci("connectors.tab")
    case .usage: .loci("usage.tab")
    }
  }
}

/// The companion's home page: its face, name and how it is, what you have done together, a button to message
/// it, and its tabs, which stay at the top as the page scrolls. The window's back button returns to the chat.
struct LociScreen: View {
  /// Where the page opens: at a tab, or the one last looked at, and what inside it is open.
  struct Opening: Hashable {
    /// `nil` opens the tab last looked at.
    var tab: LociTab?
    /// Starts that schedule open on the Timers page.
    var opened: ScheduleRef?
    /// Lights that connector's row.
    var connector: ConnectorID?
    /// Starts that page of the wiki open on the Memory page.
    var wikiPage: String?
    /// Starts that home's watch open on the Watch page.
    var watch: Home?
  }

  @State private var page: Feed<LociPage>?
  @Environment(\.sidebarShown) private var sidebarShown
  @Environment(\.companionFlight) private var flight
  @Environment(\.reducesMotion) private var reduceMotion
  @AppStorage(LociTab.key) private var rememberedTab = ""
  @State private var chosen: LociTab?
  @State private var visited: Set<LociTab> = []
  @State private var stuck = false
  @State private var risen = false
  private let opening: Opening
  private let message: (() -> Void)?

  /// `message` returns to the chat and puts the keyboard in its field; without it the page has no such button.
  init(_ opening: Opening = Opening(), message: (() -> Void)? = nil) {
    self.opening = opening
    self.message = message
  }

  init(tab: LociTab? = nil, opened: ScheduleRef? = nil, connector: ConnectorID? = nil, wikiPage: String? = nil) {
    self.init(Opening(tab: tab, opened: opened, connector: connector, wikiPage: wikiPage))
  }

  private var tab: LociTab { chosen ?? LociTab.opening(asked: opening.tab, remembered: rememberedTab) }

  private var tabSelection: Binding<LociTab> {
    Binding(
      get: { tab },
      set: {
        chosen = $0
        rememberedTab = $0.rawValue
      })
  }

  var body: some View {
    ScrollView {
      LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
        HomeHeader(page: page?.value, message: message, rise: rise)
          .padding(.horizontal, Self.margin)
          .padding(.top, Spacing.l)
          .padding(.bottom, Spacing.l)
        Section {
          content
            .padding(.horizontal, Self.margin)
            .padding(.top, 26)
            .padding(.bottom, 56)
            .rising(4, risen: risen, when: rise)
        } header: {
          VStack(spacing: 0) {
            UnderlineTabs(selection: tabSelection).padding(.horizontal, Self.margin)
            Rectangle().fill(Palette.line).frame(height: Size.hairline)
          }
          .background(Palette.canvas)
          .rising(3, risen: risen, when: rise)
        }
      }
    }
    .scrollIndicators(.never)
    .onScrollGeometryChange(for: Bool.self) {
      $0.contentOffset.y + $0.contentInsets.top > Self.stickAt
    } action: { _, past in
      stuck = past
    }
    .safeAreaInset(edge: .top, spacing: 0) { topRow }
    .background(Palette.canvas)
    .subscribing(LociHome(), into: $page)
    .onChange(of: tab, initial: true) { _, next in visited.insert(next) }
    .onAppear { risen = true }
  }

  /// The parts under the face rise in one after another only as the face flies in from the chat.
  private var rise: Bool { flight != nil && !reduceMotion }

  @ViewBuilder private var content: some View {
    if let page = page?.value {
      let shown = visited.union([tab])
      ZStack(alignment: .topLeading) {
        if shown.contains(.soul) { tabPage(.soul) { SoulTab(soul: page.soul) } }
        if shown.contains(.models) { tabPage(.models) { ModelsTab() } }
        if shown.contains(.memory) {
          tabPage(.memory) {
            MemoryTab(memory: page.memory, profile: page.profile, today: page.today, opened: opening.wikiPage)
          }
        }
        if shown.contains(.watch) { tabPage(.watch) { WatchTab(chosen: opening.watch ?? .chat) } }
        if shown.contains(.diary) { tabPage(.diary) { DiaryTab(diaries: page.diaries) } }
        if shown.contains(.timers) { tabPage(.timers) { TimersTab(opened: opening.opened) } }
        if shown.contains(.connectors) { tabPage(.connectors) { ConnectorsTab(focused: opening.connector) } }
        if shown.contains(.usage) { tabPage(.usage) { UsageTab() } }
      }
      .animation(reduceMotion ? nil : Motion.quick, value: tab)
    }
  }

  private func tabPage<Content: View>(_ target: LociTab, @ViewBuilder content: () -> Content) -> some View {
    let active = tab == target
    return content()
      .frame(height: active ? nil : 0, alignment: .top)
      .clipped()
      .opacity(active ? 1 : 0)
      .allowsHitTesting(active)
      .accessibilityHidden(!active)
  }

  /// The companion's face and name once the header has scrolled away, clear of the window's back button.
  private var topRow: some View {
    HStack(spacing: Spacing.s) {
      CompanionMini()
        .opacity(stuck ? 1 : 0)
        .offset(y: stuck || reduceMotion ? 0 : 4)
        .animation(reduceMotion ? nil : Motion.quick, value: stuck)
        .accessibilityHidden(!stuck)
      Spacer(minLength: 0)
    }
    .frame(height: Self.topRow)
    .padding(.leading, CompanionBadge.leading(sidebarShown: sidebarShown) + Size.iconButton + Spacing.xxs)
    .padding(.top, Spacing.xs)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(Palette.canvas)
  }

  /// From the page's edge to its words.
  static let margin: CGFloat = 48
  private static let topRow: CGFloat = 38
  /// How far the page scrolls before the header is gone under the tabs.
  private static let stickAt: CGFloat = 130
}

/// The companion's small face and name, at the top of its page once the header has scrolled away.
private struct CompanionMini: View {
  @Environment(\.companionName) private var name

  var body: some View {
    HStack(spacing: Spacing.xs) {
      LociAvatar(size: 22)
      (name.isEmpty ? Text(.loci("companion.title")) : Text(verbatim: name))
        .font(.system(size: 13.5, weight: .semibold))
        .foregroundStyle(Palette.ink)
        .lineLimit(1)
    }
  }
}

extension View {
  /// Comes up into place after the face, `step` places along, as the home page opens from the chat.
  func rising(_ step: Int, risen: Bool, when rises: Bool) -> some View {
    opacity(rises && !risen ? 0 : 1)
      .offset(y: rises && !risen ? 10 : 0)
      .animation(rises ? Motion.companionRise.delay(0.14 + Double(step) * 0.045) : nil, value: risen)
  }
}

extension Day {
  /// `11-17`, as the page lists days.
  var short: String {
    String(format: "%02d-%02d", month, day)
  }
}
