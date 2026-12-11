import LociModel
import SwiftUI

/// The iPhone's whole interface for the Mac the companion lives on: 「首页」 with the deck and the panels,
/// 「聊天」 with the main conversation, 「资料」 with the library, 「项目」 with the projects, and the composer
/// floating under them.
///
/// It talks to `host`, and to `machines` only to change how a Mac is reached or to forget it; `macs` are every
/// paired Mac, which `choose` shows instead and `pairAnother` adds to. While the Mac's
/// link is not `.connected`, what the host kept stays readable and the composer gives way to a line saying the
/// Mac is offline; hand over the Mac again as its link changes. The order the
/// person gives the panels on this device is kept in `panelOrder`, and what they keep to read and listen to
/// offline in `offline`; neither reaches the Mac.
public struct MobileRoot: View {
  let host: any LociModel.Host
  let mac: MacState
  let macs: [MacState]
  let control: MacControl
  let panelOrder: (any PanelOrdering)?
  let look: MobileLook
  @State private var shell: MobileShell
  @State private var listening: Listening
  @State private var downloads: Downloads?

  public init(
    host: any LociModel.Host, mac: PairedMachine, macs: [PairedMachine], machines: any PairedMachines,
    choose: @escaping (MachineID) -> Void, pairAnother: @escaping () -> Void, panelOrder: any PanelOrdering,
    offline: any OfflineShelf
  ) {
    self.host = host
    self.mac = MacState(machine: mac.machine, link: mac.link, reach: mac.reach)
    self.macs = macs.map { MacState(machine: $0.machine, link: $0.link, reach: $0.reach) }
    control = MacControl(
      setReach: { reach, id in Task { await machines.setReach(reach, for: id) } },
      remove: { id in Task { await machines.remove(id) } }, choose: choose, pairAnother: pairAnother)
    self.panelOrder = panelOrder
    look = MobileLook()
    _shell = State(initialValue: MobileShell())
    _listening = State(initialValue: Listening(host: host))
    _downloads = State(initialValue: Downloads(host: host, shelf: offline))
  }

  /// For a gallery of its screens: opens on `tab`, with `project` pushed over the pages and as `look` says, with
  /// `others` paired after this Mac. The panels keep the Mac's order; items show as kept on the device when
  /// `offline` says so. Changing how a Mac is reached, forgetting it, choosing or pairing one does nothing.
  public init(
    host: any LociModel.Host, mac: Machine, link: LociModel.Link, reach: Reach = .automatic,
    others: [PairedMachine] = [], tab: MobileTab, project: Project? = nil, look: MobileLook = MobileLook(),
    offline: (any OfflineShelf)? = nil
  ) {
    self.host = host
    self.mac = MacState(machine: mac, link: link, reach: reach)
    macs = [self.mac] + others.map { MacState(machine: $0.machine, link: $0.link, reach: $0.reach) }
    control = .none
    panelOrder = nil
    self.look = look
    let notice = look.declined.map { DeckNotice(card: $0, later: false) }
    let shell = MobileShell(tab: tab, project: project, deckNotice: notice)
    shell.quote = look.quote
    shell.reading = look.reading.flatMap { Opening($0) }
    shell.listenOpen = look.listening != nil && look.listenOpen
    shell.libraryQuery = look.searching ?? ""
    shell.openNote = look.openNote
    shell.hubOpen = look.hubOpen || look.macOpen
    shell.macDetails = look.macOpen ? mac.id : nil
    _shell = State(initialValue: shell)
    let listening = Listening(host: host)
    if let episode = look.listening {
      if look.listenWaiting { listening.show(episode) } else { listening.show(episode, at: look.listenedTo) }
    }
    _listening = State(initialValue: listening)
    _downloads = State(initialValue: offline.map { Downloads(host: host, shelf: $0) })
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
    .showingDocuments()
    .focusedSceneValue(\.mobileTarget, MobileTarget(shell: shell, host: host, offline: mac.isOffline))
    .environment(shell)
    .environment(\.host, host)
    .environment(\.panelOrder, panelOrder)
    .environment(\.itemsLook, ItemsLook(slid: look.slid, typed: look.typed))
    .environment(\.panelOpening, PanelOpening(open: Set(look.opened.map(PanelPlace.panel))))
    .environment(\.mac, mac)
    .environment(\.pairedMacs, macs)
    .environment(\.macControl, control)
    .environment(\.listening, listening)
    .environment(\.downloads, downloads)
    .phoneAppearance()
    .onChange(of: shell.listenRequest) { _, request in
      guard case .listen(let item, let place) = request else { return }
      Task { await listening.listen(to: item, at: place) }
    }
  }
}

/// The three pages, the bars over them, and a project page pushed over everything.
private struct MobileFrame: View {
  @Environment(MobileShell.self) private var shell
  let insets: ChromeInsets
  @State private var conversation = ConversationStore()
  @State private var projects: Feed<ProjectBar>?
  @State private var name: Feed<String>?
  @State private var pages = PagerProgress()

  var body: some View {
    @Bindable var shell = shell
    ZStack {
      Backdrop()
      TabPager(tabs: MobileTab.allCases, selection: $shell.tab, progress: pages) { tab in
        switch tab {
        case .home: PanelsPage(home: .chat, projects: projects?.value)
        case .chat: MobileChatTab(conversation: conversation)
        case .library: LibraryPage()
        case .projects: ProjectsPage(bar: projects?.value)
        }
      }
      .ignoresSafeArea()
      EdgeFades(insets: insets)
      VStack(spacing: 0) {
        TopBar(progress: pages)
        Spacer(minLength: 0)
        MobileFoot(conversation: conversation)
      }
      .padding(.horizontal, Metrics.gutter)
      MobileOverlays(projects: projects?.value)
    }
    .environment(\.chromeInsets, insets)
    .environment(\.companionName, name?.value ?? "Loci")
    .followingConversation(.main, into: conversation)
    .subscribing(WatchProjects(), into: $projects)
    .subscribing(CompanionName(), into: $name)
  }
}

private struct MobileChatTab: View {
  let conversation: ConversationStore

  var body: some View {
    ChatPage(conversation: conversation.feed)
  }
}

private struct MobileFoot: View {
  @Environment(MobileShell.self) private var shell
  @Environment(\.mac) private var mac
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  let conversation: ConversationStore

  var body: some View {
    VStack(spacing: 0) {
      WaitingLinksBar()
      if let notice = shell.deckNotice {
        DeckNoticeBar(notice: notice)
          .padding(.bottom, 10)
          .transition(.move(edge: .bottom).combined(with: .opacity))
      }
      if let mac, mac.isOffline {
        OfflineBar(mac: mac)
      } else {
        ComposerBar(
          conversation: .main, running: conversation.isRunning, showsConversation: shell.tab == .chat
        ) {
          if shell.tab != .chat { shell.tab = .chat }
        }
      }
    }
    .animation(Motion.spring(reduced: reduceMotion), value: shell.deckNotice)
  }
}

private struct MobileOverlays: View {
  @Environment(MobileShell.self) private var shell
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  let projects: ProjectBar?

  var body: some View {
    ZStack {
      if let project = shell.project {
        ProjectPage(project: project, projects: projects)
          .transition(.move(edge: .trailing))
          .zIndex(1)
      }
      if let reading = shell.reading {
        ReadingView(opening: reading)
          .swipesBack { shell.reading = nil }
          .transition(.move(edge: .trailing))
          .zIndex(1.5)
      }
      if shell.listenOpen {
        ListenPage()
          .transition(.move(edge: .bottom))
          .zIndex(3)
      }
    }
    .animation(Motion.glide(reduced: reduceMotion), value: shell.project?.id)
    .animation(Motion.glide(reduced: reduceMotion), value: shell.reading)
    .animation(Motion.glide(reduced: reduceMotion), value: shell.listenOpen)
  }
}

/// How the interface starts in a gallery of its screens: panels of the page shown opened out, items
/// slid partway, words typed at the foot of sections, a card just declined, a line asked about, the hub open.
public struct MobileLook {
  /// The names of the page's own panels opened out: the project's when a project is pushed, the chat's otherwise.
  public var opened: Set<String>
  /// How far items are slid, by their id: right to tick, left to pin.
  public var slid: [String: CGFloat]
  /// Words in the new-item row of sections, by the section's id.
  public var typed: [String: String]
  public var declined: NextUp?
  /// A line of a panel already asked about, above the composer.
  public var quote: String?
  /// An article or a book open over the pages.
  public var reading: Item?
  /// A podcast in the player, `listenedTo` into it; the player open over everything when `listenOpen`.
  public var listening: Item?
  public var listenedTo: Duration = .zero
  public var listenOpen = false
  /// The episode in the player before the Mac has said where it was left.
  public var listenWaiting = false
  /// Words in the library's search.
  public var searching: String?
  /// A highlight of the article being read, open over it.
  public var openNote: EntityID?
  public var hubOpen: Bool
  /// The Mac's sheet up over the hub.
  public var macOpen: Bool

  public init(
    opened: Set<String> = [], slid: [String: CGFloat] = [:], typed: [String: String] = [:], declined: NextUp? = nil,
    quote: String? = nil, reading: Item? = nil, listening: Item? = nil, listenedTo: Duration = .zero,
    listenOpen: Bool = false, listenWaiting: Bool = false, searching: String? = nil, openNote: EntityID? = nil,
    hubOpen: Bool = false,
    macOpen: Bool = false
  ) {
    self.opened = opened
    self.slid = slid
    self.typed = typed
    self.declined = declined
    self.quote = quote
    self.reading = reading
    self.listening = listening
    self.listenedTo = listenedTo
    self.listenOpen = listenOpen
    self.listenWaiting = listenWaiting
    self.searching = searching
    self.openNote = openNote
    self.hubOpen = hubOpen
    self.macOpen = macOpen
  }
}
