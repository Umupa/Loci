import LociGlance
import LociModel
import SwiftUI

/// A window wide enough for the conversation to stay on screen: the panels on the left, in one column or two, or
/// the projects when 「项目」 is chosen; the main conversation on the right with its own composer. The bar of tabs
/// keeps 「首页 / 项目」 only, and a project opens over both sides in the same way.
struct BesideFrame: View {
  let insets: ChromeInsets
  let layout: MobileLayout
  @State private var conversation = ConversationStore()
  @State private var projects: Feed<ProjectBar>?
  @State private var name: Feed<String>?

  var body: some View {
    ZStack {
      Backdrop()
      HStack(spacing: 0) {
        BesideTabs(projects: projects?.value)
          .frame(width: layout.panels)
          .ignoresSafeArea()
        BesideChatPane(conversation: conversation)
          .frame(width: layout.talk)
          .ignoresSafeArea()
      }
      EdgeFades(insets: insets)
      BesideTalkFoot(conversation: conversation)
        .frame(width: layout.talk)
        .frame(maxWidth: .infinity, alignment: .trailing)
      BesideTopChrome()
      BesideOverlays(layout: layout, projects: projects?.value)
    }
    .environment(\.chromeInsets, insets)
    .environment(\.companionName, name?.value ?? "Loci")
    .followingConversation(.main, into: conversation)
    .subscribing(WatchProjects(), into: $projects)
    .subscribing(CompanionName(), into: $name)
  }
}

/// Keeps each visited left-pane tab mounted in a `ZStack` so switching between panels, library, and projects
/// never tears down scroll positions or subscriptions.
private struct BesideTabs: View {
  @Environment(MobileShell.self) private var shell
  let projects: ProjectBar?
  @State private var visited = VisitedTabs<BesideTab>()

  private var active: BesideTab { BesideTab(shell.tab) }

  var body: some View {
    let active = self.active
    ZStack {
      if visited.isMounted(.home, current: active) {
        PanelsPage(home: .chat, projects: projects)
          .opacity(active == .home ? 1 : 0)
          .allowsHitTesting(active == .home)
          .accessibilityHidden(active != .home)
      }
      if visited.isMounted(.library, current: active) {
        LibraryPage()
          .opacity(active == .library ? 1 : 0)
          .allowsHitTesting(active == .library)
          .accessibilityHidden(active != .library)
      }
      if visited.isMounted(.projects, current: active) {
        ProjectsPage(bar: projects)
          .opacity(active == .projects ? 1 : 0)
          .allowsHitTesting(active == .projects)
          .accessibilityHidden(active != .projects)
      }
    }
    .onChange(of: active, initial: true) { _, next in visited.visit(next) }
  }
}

private struct BesideChatPane: View {
  let conversation: ConversationStore

  var body: some View {
    ChatPage(conversation: conversation.feed)
  }
}

private struct BesideTalkFoot: View {
  let conversation: ConversationStore

  var body: some View {
    TalkFoot(conversation: .main, running: conversation.isRunning, notices: true)
  }
}

private struct BesideTopChrome: View {
  @Environment(MobileShell.self) private var shell

  var body: some View {
    if shell.reading == nil {
      VStack(spacing: 0) {
        TopBar(tabs: [.home, .library, .projects])
        Spacer(minLength: 0)
      }
      .padding(.horizontal, Metrics.gutter)
    }
  }
}

private struct BesideOverlays: View {
  @Environment(MobileShell.self) private var shell
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  let layout: MobileLayout
  let projects: ProjectBar?

  var body: some View {
    ZStack {
      if let reading = shell.reading {
        ReadingView(opening: reading)
          .frame(width: layout.panels)
          .frame(maxWidth: .infinity, alignment: .leading)
          .transition(.move(edge: .leading))
          .zIndex(0.5)
      }
      if let project = shell.project {
        ProjectPage(project: project, projects: projects)
          .transition(.move(edge: .trailing))
          .zIndex(1)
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

/// The foot of the conversation's side of a wide window: its composer, or the line saying the Mac is offline.
/// `notices` shows what was just done to a next-up card above it. Drawn over the fades at the window's foot.
struct TalkFoot: View {
  @Environment(MobileShell.self) private var shell
  @Environment(\.mac) private var mac
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  let conversation: ConversationRef
  let running: Bool
  var notices = false

  var body: some View {
    VStack(spacing: 0) {
      Spacer(minLength: 0)
      if notices, let notice = shell.deckNotice {
        DeckNoticeBar(notice: notice)
          .padding(.bottom, 10)
          .transition(.move(edge: .bottom).combined(with: .opacity))
      }
      if let mac, mac.isOffline {
        OfflineBar(mac: mac)
      } else {
        ComposerBar(conversation: conversation, running: running)
      }
    }
    .padding(.horizontal, Metrics.gutter)
    .animation(Motion.spring(reduced: reduceMotion), value: shell.deckNotice)
  }
}
