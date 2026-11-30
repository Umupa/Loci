import LociModel
import SwiftUI

/// The iPhone's whole interface for the Mac the companion lives on: 「首页」 with the deck and the panels,
/// 「聊天」 with the main conversation, 「项目」 with the projects, and the composer floating under all three.
///
/// It only talks to `host`. While `link` is not `.connected`, what the host kept stays readable and the
/// composer gives way to a line saying the Mac is offline; hand over a new `link` as it changes. The order the
/// person gives the panels on this device is kept in `panelOrder`, never on the Mac.
public struct MobileRoot: View {
  let host: any LociModel.Host
  let mac: Machine
  let link: LociModel.Link
  let panelOrder: (any PanelOrdering)?
  let look: MobileLook
  @State private var shell: MobileShell

  public init(host: any LociModel.Host, mac: Machine, link: LociModel.Link, panelOrder: any PanelOrdering) {
    self.host = host
    self.mac = mac
    self.link = link
    self.panelOrder = panelOrder
    look = MobileLook()
    _shell = State(initialValue: MobileShell())
  }

  /// For a gallery of its screens: opens on `tab`, with `project` pushed over the pages and as `look` says.
  /// The panels keep the Mac's order, as nothing is kept on the device.
  public init(
    host: any LociModel.Host, mac: Machine, link: LociModel.Link, tab: MobileTab, project: Project? = nil,
    look: MobileLook = MobileLook()
  ) {
    self.host = host
    self.mac = mac
    self.link = link
    panelOrder = nil
    self.look = look
    let page = project.map { Home.project($0.id) } ?? .chat
    let expanded = look.expanded.map { panel in
      ExpandedPanel(
        ref: PanelRef(panel.name, in: page), key: panel.name, page: page, panel: panel, card: MobileLook.card)
    }
    let notice = look.declined.map { DeckNotice(card: $0, later: false) }
    let shell = MobileShell(tab: tab, project: project, expanded: expanded, deckNotice: notice)
    shell.quote = look.quote
    _shell = State(initialValue: shell)
  }

  public var body: some View {
    GeometryReader { proxy in
      let insets = ChromeInsets(top: proxy.safeAreaInsets.top, bottom: proxy.safeAreaInsets.bottom)
      let layout = MobileLayout(width: proxy.size.width + proxy.safeAreaInsets.leading + proxy.safeAreaInsets.trailing)
      Group {
        if layout.showsTalk {
          BesideFrame(insets: insets, layout: layout)
        } else {
          MobileFrame(insets: insets)
        }
      }
      .environment(\.mobileLayout, layout)
      .onChange(of: layout.showsTalk, initial: true) { _, wide in shell.showsTalk = wide }
    }
    .focusedSceneValue(\.mobileTarget, MobileTarget(shell: shell, host: host, offline: link != .connected))
    .environment(shell)
    .environment(\.host, host)
    .environment(\.panelOrder, panelOrder)
    .environment(\.itemsLook, ItemsLook(slid: look.slid, typed: look.typed))
    .environment(\.mac, MacState(machine: mac, link: link))
  }
}

/// The three pages, the bars over them, and a project page pushed over everything.
private struct MobileFrame: View {
  @Environment(MobileShell.self) private var shell
  @Environment(\.mac) private var mac
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  let insets: ChromeInsets
  @State private var conversation: Feed<Conversation>?
  @State private var projects: Feed<ProjectBar>?
  @State private var name: Feed<String>?

  var body: some View {
    @Bindable var shell = shell
    ZStack {
      Backdrop()
      TabPager(tabs: MobileTab.allCases, selection: $shell.tab) { tab in
        switch tab {
        case .home: PanelsPage(home: .chat, projects: projects?.value)
        case .chat: ChatPage(conversation: conversation)
        case .projects: ProjectsPage(bar: projects?.value)
        }
      }
      .ignoresSafeArea()
      EdgeFades(insets: insets)
      VStack(spacing: 0) {
        TopBar()
        Spacer(minLength: 0)
        foot
      }
      .padding(.horizontal, Metrics.gutter)
      if let project = shell.project {
        ProjectPage(project: project, projects: projects?.value)
          .transition(.move(edge: .trailing))
          .zIndex(1)
      }
      if let expanded = shell.expanded {
        PanelSheet(expanded: expanded)
          .id(expanded.key)
          .zIndex(2)
      }
    }
    .animation(Motion.glide(reduced: reduceMotion), value: shell.project?.id)
    .animation(Motion.spring(reduced: reduceMotion), value: shell.deckNotice)
    .environment(\.chromeInsets, insets)
    .environment(\.companionName, name?.value ?? "Loci")
    .subscribing(OneConversation(.main), into: $conversation)
    .subscribing(WatchProjects(), into: $projects)
    .subscribing(CompanionName(), into: $name)
  }

  @ViewBuilder private var foot: some View {
    WaitingLinksBar()
    if let notice = shell.deckNotice {
      DeckNoticeBar(notice: notice)
        .padding(.bottom, 10)
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }
    if let mac, mac.isOffline {
      OfflineBar(name: mac.machine.name)
    } else {
      ComposerBar(
        conversation: .main, running: conversation?.value?.turn != nil, showsConversation: shell.tab == .chat
      ) {
        if shell.tab != .chat { shell.tab = .chat }
      }
    }
  }
}

/// How the interface starts in a gallery of its screens: a panel of the page shown open full screen, items
/// slid partway, words typed at the foot of sections, a card just declined, a line asked about.
public struct MobileLook {
  /// One of the page's own panels: the project's when a project is pushed, the chat's otherwise.
  public var expanded: Panel?
  /// How far items are slid, by their id: right to tick, left to pin.
  public var slid: [String: CGFloat]
  /// Words in the new-item row of sections, by the section's id.
  public var typed: [String: String]
  public var declined: NextUp?
  /// A line of a panel already asked about, above the composer.
  public var quote: String?

  public init(
    expanded: Panel? = nil, slid: [String: CGFloat] = [:], typed: [String: String] = [:], declined: NextUp? = nil,
    quote: String? = nil
  ) {
    self.expanded = expanded
    self.slid = slid
    self.typed = typed
    self.declined = declined
    self.quote = quote
  }

  /// Where the card of a panel opened in a gallery would have been.
  static let card = CGRect(x: 16, y: 360, width: 370, height: 320)
}
