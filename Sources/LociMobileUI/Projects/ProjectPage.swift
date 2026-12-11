import LociGlance
import LociModel
import SwiftUI

/// The two halves of a project page.
enum ProjectSegment: Hashable, CaseIterable, Sendable {
  case panels, talk

  var name: LocalizedStringResource {
    switch self {
    case .panels: .mobile("project.panels")
    case .talk: .mobile("project.talk")
    }
  }
}

/// A project pushed over the three pages: 「面板」 with its seal and name over its deck and panels, 「对话」 with
/// its conversation, and the way back at the top left. A swipe in from the left edge drags it back under the finger.
struct ProjectPage: View {
  @Environment(MobileShell.self) private var shell
  @Environment(\.mobileLayout) private var layout
  @Environment(\.chromeInsets) private var insets
  @Environment(\.host) private var host
  @Environment(\.colorScheme) private var scheme
  let project: Project
  let projects: ProjectBar?
  @State private var conversation = ConversationStore()
  @State private var halvesProgress = PagerProgress()

  var body: some View {
    Group {
      if layout.showsTalk {
        beside
      } else {
        halves
      }
    }
    .swipesBack { shell.project = nil }
    .followingConversation(.project(project.id), into: conversation)
    .task(id: project.id) { _ = try? await host.run(SeeProject(project.id)) }
  }

  /// In a wide window: the project's panels on the left, its conversation on the right, and its seal and name
  /// where the capsule of halves would be.
  private var beside: some View {
    ZStack {
      Rectangle()
        .fill(Ink.paper.color(in: scheme))
        .ignoresSafeArea()
        .shadow(color: .black.opacity(0.25), radius: 20, x: -10)
      Backdrop()
      HStack(spacing: 0) {
        PanelsPage(home: .project(project.id), projects: projects)
          .frame(width: layout.panels)
          .ignoresSafeArea()
        ProjectChatPane(conversation: conversation)
          .frame(width: layout.talk)
          .ignoresSafeArea()
      }
      EdgeFades(insets: insets)
      ProjectTalkFoot(conversation: .project(project.id), store: conversation)
        .frame(width: layout.talk)
        .frame(maxWidth: .infinity, alignment: .trailing)
      VStack(spacing: 0) {
        HStack {
          GlassCircleButton(symbol: "chevron.left", label: .mobile("project.back")) { shell.project = nil }
          Spacer(minLength: 0)
          HStack(spacing: 10) {
            Stamp(project, size: 30)
            Text(project.name.map { LocalizedStringResource(stringLiteral: $0) } ?? .mobile("project.unnamed"))
              .font(Typeface.tab).foregroundStyle(Ink.ink).lineLimit(1)
          }
          .padding(.leading, 10)
          .padding(.trailing, 18)
          .frame(height: Metrics.chrome)
          .lociGlass(in: .capsule)
          Spacer(minLength: 0)
          Color.clear.frame(width: Metrics.chrome, height: Metrics.chrome)
        }
        Spacer(minLength: 0)
      }
      .padding(.horizontal, Metrics.gutter)
    }
  }

  /// On a phone: 「面板」 and 「对话」, swiped between.
  private var halves: some View {
    @Bindable var shell = shell
    return ZStack {
      Rectangle()
        .fill(Ink.paper.color(in: scheme))
        .ignoresSafeArea()
        .shadow(color: .black.opacity(0.25), radius: 20, x: -10)
      Backdrop()
      TabPager(tabs: ProjectSegment.allCases, selection: $shell.projectSegment, progress: halvesProgress) { segment in
        switch segment {
        case .panels:
          PanelsPage(home: .project(project.id), projects: projects) { title }
        case .talk:
          ProjectChatPane(conversation: conversation)
        }
      }
      .ignoresSafeArea()
      EdgeFades(insets: insets)
      VStack(spacing: 0) {
        HStack {
          GlassCircleButton(symbol: "chevron.left", label: .mobile("project.back")) { shell.project = nil }
          Spacer(minLength: 0)
          TabPill(
            tabs: ProjectSegment.allCases, selection: $shell.projectSegment, progress: halvesProgress, width: 84,
            name: \.name)
          Spacer(minLength: 0)
          Color.clear.frame(width: Metrics.chrome, height: Metrics.chrome)
        }
        Spacer(minLength: 0)
        ProjectHalfFoot(conversation: .project(project.id), store: conversation)
      }
      .padding(.horizontal, Metrics.gutter)
    }
  }

  private var title: some View {
    HStack(spacing: 14) {
      Stamp(project, size: 56)
      Text(project.name.map { LocalizedStringResource(stringLiteral: $0) } ?? .mobile("project.unnamed"))
        .font(Typeface.pageTitle).foregroundStyle(Ink.ink).lineLimit(1)
      Spacer(minLength: 0)
    }
    .padding(.horizontal, 4)
    .padding(.top, 2)
    .padding(.bottom, 8)
  }
}

private struct ProjectChatPane: View {
  let conversation: ConversationStore

  var body: some View {
    ChatPage(conversation: conversation.feed)
  }
}

private struct ProjectTalkFoot: View {
  let conversation: ConversationRef
  let store: ConversationStore

  var body: some View {
    TalkFoot(conversation: conversation, running: store.isRunning)
  }
}

private struct ProjectHalfFoot: View {
  @Environment(MobileShell.self) private var shell
  @Environment(\.mac) private var mac
  let conversation: ConversationRef
  let store: ConversationStore

  var body: some View {
    if let mac, mac.isOffline {
      OfflineBar(mac: mac)
    } else {
      ComposerBar(
        conversation: conversation, running: store.isRunning, showsConversation: shell.projectSegment == .talk
      ) {
        shell.projectSegment = .talk
      }
    }
  }
}
