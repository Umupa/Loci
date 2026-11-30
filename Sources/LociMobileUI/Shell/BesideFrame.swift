import LociGlance
import LociModel
import SwiftUI

/// A window wide enough for the conversation to stay on screen: the panels on the left, in one column or two, or
/// the projects when 「项目」 is chosen; the main conversation on the right with its own composer. The bar of tabs
/// keeps 「首页 / 项目」 only, and a project opens over both sides in the same way.
struct BesideFrame: View {
  @Environment(MobileShell.self) private var shell
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  let insets: ChromeInsets
  let layout: MobileLayout
  @State private var conversation: Feed<Conversation>?
  @State private var projects: Feed<ProjectBar>?
  @State private var name: Feed<String>?

  var body: some View {
    ZStack {
      Backdrop()
      HStack(spacing: 0) {
        Group {
          if shell.tab == .projects {
            ProjectsPage(bar: projects?.value)
          } else if shell.tab == .library {
            LibraryPage()
          } else {
            PanelsPage(home: .chat, projects: projects?.value)
          }
        }
        .frame(width: layout.panels)
        .ignoresSafeArea()
        ChatPage(conversation: conversation)
          .frame(width: layout.talk)
          .ignoresSafeArea()
      }
      EdgeFades(insets: insets)
      TalkFoot(conversation: .main, running: conversation?.value?.turn != nil, notices: true)
        .frame(width: layout.talk)
        .frame(maxWidth: .infinity, alignment: .trailing)
      if shell.reading == nil {
        VStack(spacing: 0) {
          TopBar(tabs: [.home, .library, .projects])
          Spacer(minLength: 0)
        }
        .padding(.horizontal, Metrics.gutter)
      }
      if let reading = shell.reading {
        ReadingView(opening: reading)
          .frame(width: layout.panels)
          .frame(maxWidth: .infinity, alignment: .leading)
          .transition(.move(edge: .leading))
          .zIndex(0.5)
      }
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
      if shell.listenOpen {
        ListenPage()
          .transition(.move(edge: .bottom))
          .zIndex(3)
      }
    }
    .animation(Motion.glide(reduced: reduceMotion), value: shell.project?.id)
    .animation(Motion.glide(reduced: reduceMotion), value: shell.reading)
    .animation(Motion.glide(reduced: reduceMotion), value: shell.listenOpen)
    .animation(Motion.spring(reduced: reduceMotion), value: shell.deckNotice)
    .environment(\.chromeInsets, insets)
    .environment(\.companionName, name?.value ?? "Loci")
    .subscribing(OneConversation(.main), into: $conversation)
    .subscribing(WatchProjects(), into: $projects)
    .subscribing(CompanionName(), into: $name)
  }
}

/// The foot of the conversation's side of a wide window: its composer, or the line saying the Mac is offline.
/// `notices` shows what was just done to a next-up card above it. Drawn over the fades at the window's foot.
struct TalkFoot: View {
  @Environment(MobileShell.self) private var shell
  @Environment(\.mac) private var mac
  let conversation: ConversationRef
  let running: Bool
  var notices = false

  var body: some View {
    VStack(spacing: 0) {
      Spacer(minLength: 0)
      ListenBar()
      if notices, let notice = shell.deckNotice {
        DeckNoticeBar(notice: notice)
          .padding(.bottom, 10)
          .transition(.move(edge: .bottom).combined(with: .opacity))
      }
      if let mac, mac.isOffline {
        OfflineBar(name: mac.machine.name)
      } else {
        ComposerBar(conversation: conversation, running: running)
      }
    }
    .padding(.horizontal, Metrics.gutter)
  }
}
