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
/// its conversation, and the way back at the top left. A swipe in from the left edge goes back too.
struct ProjectPage: View {
  @Environment(MobileShell.self) private var shell
  @Environment(\.chromeInsets) private var insets
  @Environment(\.mac) private var mac
  @Environment(\.host) private var host
  let project: Project
  let projects: ProjectBar?
  @State private var conversation: Feed<Conversation>?

  var body: some View {
    @Bindable var shell = shell
    ZStack {
      Backdrop()
      TabPager(tabs: ProjectSegment.allCases, selection: $shell.projectSegment) { segment in
        switch segment {
        case .panels:
          PanelsPage(home: .project(project.id), projects: projects) { title }
        case .talk:
          ChatPage(conversation: conversation)
        }
      }
      .ignoresSafeArea()
      EdgeFades(insets: insets)
      VStack(spacing: 0) {
        HStack {
          GlassCircleButton(symbol: "chevron.left", label: .mobile("project.back")) { shell.project = nil }
          Spacer(minLength: 0)
          TabPill(tabs: ProjectSegment.allCases, selection: $shell.projectSegment, width: 84, name: \.name)
          Spacer(minLength: 0)
          Color.clear.frame(width: Metrics.chrome, height: Metrics.chrome)
        }
        Spacer(minLength: 0)
        if let mac, mac.isOffline {
          OfflineBar(name: mac.machine.name)
        } else {
          ComposerBar(
            conversation: .project(project.id), running: conversation?.value?.turn != nil,
            showsConversation: shell.projectSegment == .talk
          ) {
            shell.projectSegment = .talk
          }
        }
      }
      .padding(.horizontal, Metrics.gutter)
      Color.clear.frame(width: 20).contentShape(.rect)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .gesture(DragGesture(minimumDistance: 10).onEnded { if $0.translation.width > 80 { shell.project = nil } })
    }
    .shadow(color: .black.opacity(0.25), radius: 20, x: -10)
    .subscribing(OneConversation(.project(project.id)), into: $conversation)
    .task(id: project.id) { _ = try? await host.run(SeeProject(project.id)) }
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
