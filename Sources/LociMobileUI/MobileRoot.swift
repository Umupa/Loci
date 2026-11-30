import LociModel
import SwiftUI

/// The iPhone's whole interface for the Mac the companion lives on: 「首页」 with the deck and the panels,
/// 「聊天」 with the main conversation, 「项目」 with the projects, and the composer floating under all three.
///
/// It only talks to `host`. While `link` is not `.connected`, what the host kept stays readable and the
/// composer gives way to a line saying the Mac is offline; hand over a new `link` as it changes.
public struct MobileRoot: View {
  let host: any LociModel.Host
  let mac: Machine
  let link: LociModel.Link
  @State private var shell: MobileShell

  public init(host: any LociModel.Host, mac: Machine, link: LociModel.Link) {
    self.init(host: host, mac: mac, link: link, tab: .home)
  }

  /// Opens on `tab`, with `project` pushed over the pages when given.
  public init(host: any LociModel.Host, mac: Machine, link: LociModel.Link, tab: MobileTab, project: Project? = nil) {
    self.host = host
    self.mac = mac
    self.link = link
    _shell = State(initialValue: MobileShell(tab: tab, project: project))
  }

  public var body: some View {
    GeometryReader { proxy in
      MobileFrame(insets: ChromeInsets(top: proxy.safeAreaInsets.top, bottom: proxy.safeAreaInsets.bottom))
    }
    .environment(shell)
    .environment(\.host, host)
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
    }
    .animation(Motion.glide(reduced: reduceMotion), value: shell.project?.id)
    .environment(\.chromeInsets, insets)
    .environment(\.companionName, name?.value ?? "Loci")
    .subscribing(OneConversation(.main), into: $conversation)
    .subscribing(WatchProjects(), into: $projects)
    .subscribing(CompanionName(), into: $name)
  }

  @ViewBuilder private var foot: some View {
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
