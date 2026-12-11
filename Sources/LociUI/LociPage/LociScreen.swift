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
    .loci(String.LocalizationValue(copyKey))
  }

  var copyKey: String {
    switch self {
    case .soul: "loci.soul"
    case .memory: "loci.memory"
    case .watch: "loci.watch"
    case .diary: "loci.diary"
    case .models: "loci.models"
    case .timers: "loci.timers"
    case .connectors: "connectors.tab"
    case .usage: "usage.tab"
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
  @State private var pageVersion = 0
  @State private var messageBox = LociMessageBox()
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
    messageBox.action = message
    return ScrollView {
      LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
        EquatableHomeHeader(
          page: page?.value, pageVersion: pageVersion, hasMessage: message != nil, messageBox: messageBox, rise: rise
        )
        .equatable()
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
            LociUnderlineTabs(selection: tabSelection).padding(.horizontal, Self.margin)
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
    .onChange(of: page?.value) { pageVersion += 1 }
    .onChange(of: tab, initial: true) { _, next in visited.insert(next) }
    .onAppear { risen = true }
  }

  /// The parts under the face rise in one after another only as the face flies in from the chat.
  private var rise: Bool { flight != nil && !reduceMotion }

  @ViewBuilder private var content: some View {
    if let page = page?.value {
      let shown = LociTab.allCases.filter { visited.contains($0) || $0 == tab }
      ActiveLociTabLayout(active: tab) {
        ForEach(shown, id: \.self) { target in
          let isCurrent = target == tab
          EquatableLociTabSlot(target: target, page: page, pageVersion: pageVersion, opening: opening)
            .equatable()
            .opacity(isCurrent ? 1 : 0)
            .allowsHitTesting(isCurrent)
            .accessibilityHidden(!isCurrent)
            .zIndex(isCurrent ? 1 : 0)
            .layoutValue(key: LociTabIndexKey.self, value: target)
        }
      }
    }
  }

  /// The companion's face and name once the header has scrolled away, clear of the window's back button.
  private var topRow: some View {
    HStack(spacing: Spacing.s) {
      CompanionMini()
        .equatable()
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
private struct CompanionMini: View, Equatable {
  @Environment(\.companionName) private var name
  @Environment(\.locale) private var locale

  nonisolated static func == (lhs: Self, rhs: Self) -> Bool { true }

  var body: some View {
    HStack(spacing: Spacing.xs) {
      LociAvatar(size: 22)
      Text(verbatim: name.isEmpty ? LociCopy.string("companion.title", locale: locale) : name)
        .font(.system(size: 13.5, weight: .semibold))
        .foregroundStyle(Palette.ink)
        .lineLimit(1)
    }
  }
}

@MainActor
private final class LociMessageBox {
  var action: (() -> Void)?
}

/// Equatable wrapper around `HomeHeader` so switching tabs in `LociScreen` never re-evaluates header copy or layout.
private struct EquatableHomeHeader: View, Equatable {
  let page: LociPage?
  let pageVersion: Int
  let hasMessage: Bool
  let messageBox: LociMessageBox
  let rise: Bool

  nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
    lhs.pageVersion == rhs.pageVersion
      && (lhs.page != nil) == (rhs.page != nil)
      && lhs.hasMessage == rhs.hasMessage
      && lhs.messageBox === rhs.messageBox
      && lhs.rise == rhs.rise
  }

  var body: some View {
    HomeHeader(page: page, message: hasMessage ? { messageBox.action?() } : nil, rise: rise)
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

/// Tab strip for `LociScreen` using cached localized labels so switching tabs avoids bundle plist lookups.
private struct LociUnderlineTabs: View {
  @Binding var selection: LociTab
  @Environment(\.reducesMotion) private var reduceMotion
  @Environment(\.locale) private var locale
  @Namespace private var line

  var body: some View {
    HStack(spacing: 0) {
      ForEach(Array(LociTab.groups.enumerated()), id: \.offset) { index, group in
        if index > 0 {
          Rectangle().fill(Palette.lineStrong).frame(width: Size.hairline, height: 14).padding(.horizontal, 10)
        }
        ForEach(group, id: \.self) { tab in
          button(tab)
        }
      }
    }
    .padding(.horizontal, -Self.inset)
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  private func button(_ tab: LociTab) -> some View {
    let chosen = tab == selection
    return Button {
      withAnimation(reduceMotion ? nil : Motion.slider) { selection = tab }
    } label: {
      Text(verbatim: LociCopy.string(tab.copyKey, locale: locale))
        .font(.system(size: 13.5, weight: chosen ? .semibold : .regular))
        .foregroundStyle(chosen ? Palette.ink : Palette.inkMuted)
        .padding(.horizontal, Self.inset)
        .padding(.top, 11)
        .padding(.bottom, 12)
        .overlay(alignment: .bottom) {
          if reduceMotion {
            Capsule()
              .fill(Palette.accent)
              .frame(height: 2.5)
              .padding(.horizontal, Self.inset)
              .opacity(chosen ? 1 : 0)
          } else if chosen {
            Capsule()
              .fill(Palette.accent)
              .frame(height: 2.5)
              .padding(.horizontal, Self.inset)
              .matchedGeometryEffect(id: "line", in: line)
          }
        }
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityAddTraits(chosen ? .isSelected : [])
  }

  private static let inset: CGFloat = 12
}

private struct LociTabIndexKey: LayoutValueKey {
  static let defaultValue: LociTab? = nil
}

/// Keeps visited `LociScreen` tabs mounted while sizing strictly to the active tab so `ScrollView` always gets
/// exact live intrinsic height without clipping content or card shadows.
private struct ActiveLociTabLayout: Layout {
  let active: LociTab

  struct Cache {
    var width: CGFloat = -1
    var tabSizes: [LociTab: CGSize] = [:]
  }

  func makeCache(subviews: Subviews) -> Cache {
    Cache()
  }

  func updateCache(_ cache: inout Cache, subviews: Subviews) {}

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) -> CGSize {
    let width = proposal.width ?? 0
    if abs(cache.width - width) > 0.5 {
      cache.tabSizes.removeAll(keepingCapacity: true)
      cache.width = width
    }
    guard let current = subviews.first(where: { $0[LociTabIndexKey.self] == active }) ?? subviews.first else {
      return CGSize(width: width, height: 0)
    }
    let size = current.sizeThatFits(ProposedViewSize(width: width, height: nil))
    if let tab = current[LociTabIndexKey.self] {
      cache.tabSizes[tab] = size
    }
    return CGSize(width: width, height: size.height)
  }

  func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) {
    for subview in subviews {
      let tab = subview[LociTabIndexKey.self]
      if tab == active {
        if let tab { cache.tabSizes[tab] = bounds.size }
        subview.place(at: bounds.origin, proposal: ProposedViewSize(width: bounds.width, height: bounds.height))
      } else {
        let keptHeight = tab.flatMap { cache.tabSizes[$0]?.height } ?? bounds.height
        subview.place(at: bounds.origin, proposal: ProposedViewSize(width: bounds.width, height: keptHeight))
      }
    }
  }
}

/// Equatable tab slot so switching tabs in `LociScreen` skips re-evaluating inactive and unchanged visited tabs.
private struct EquatableLociTabSlot: View, Equatable {
  let target: LociTab
  let page: LociPage
  let pageVersion: Int
  let opening: LociScreen.Opening

  nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
    lhs.target == rhs.target && lhs.pageVersion == rhs.pageVersion && lhs.opening == rhs.opening
  }

  var body: some View {
    switch target {
    case .soul: SoulTab(soul: page.soul)
    case .models: ModelsTab()
    case .memory: MemoryTab(memory: page.memory, profile: page.profile, today: page.today, opened: opening.wikiPage)
    case .watch: WatchTab(chosen: opening.watch ?? .chat)
    case .diary: DiaryTab(diaries: page.diaries)
    case .timers: TimersTab(opened: opening.opened)
    case .connectors: ConnectorsTab(focused: opening.connector)
    case .usage: UsageTab()
    }
  }
}
