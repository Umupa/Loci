import LociGlance
import LociModel
import SwiftUI

/// 「项目」: each open project as a card with its seal, its name and what it is doing now. Tapping one pushes its
/// page over the three.
struct ProjectsPage: View {
  @Environment(\.mobileLayout) private var layout
  @Environment(\.chromeInsets) private var insets
  @Environment(MobileShell.self) private var shell
  let bar: ProjectBar?

  var body: some View {
    ScrollView {
      LazyVGrid(
        columns: Array(repeating: GridItem(.flexible(), spacing: 12, alignment: .top), count: layout.columns),
        spacing: 12
      ) {
        ForEach(bar?.projects ?? []) { project in
          let unseen = bar?.unseen.contains(project.id) == true
          Button {
            shell.projectSegment = .panels
            shell.project = project
          } label: {
            ProjectCard(project: project, unseen: unseen)
          }
          .buttonStyle(PressStyle())
          .pointerLift()
          .accessibilityValue(unseen ? Text(.mobile("project.unseen")) : Text(verbatim: ""))
        }
      }
    }
    .pageMargins(insets)
  }
}

private struct ProjectCard: View {
  let project: Project
  let unseen: Bool

  var body: some View {
    HStack(spacing: 14) {
      Stamp(project, size: 46, unseen: unseen)
      VStack(alignment: .leading, spacing: 3) {
        Text(project.name.map { LocalizedStringResource(stringLiteral: $0) } ?? .mobile("project.unnamed"))
          .font(.system(size: 18, weight: .semibold)).foregroundStyle(Ink.ink)
        if !project.summary.isEmpty {
          Text(verbatim: project.summary).font(Typeface.small).foregroundStyle(Ink.inkMuted)
        }
      }
      .lineLimit(1)
      .frame(maxWidth: .infinity, alignment: .leading)
      Image(systemName: "chevron.right").font(.system(size: 14, weight: .semibold)).foregroundStyle(Ink.inkFaint)
    }
    .padding(.leading, 16)
    .padding(.trailing, 18)
    .padding(.vertical, 16)
    .cardFace(corner: 26)
    .contentShape(.rect(cornerRadius: 26))
  }
}

/// Shrinks a little while pressed.
struct PressStyle: ButtonStyle {
  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .scaleEffect(configuration.isPressed ? 0.97 : 1)
      .animation(.spring(duration: 0.25, bounce: 0.3), value: configuration.isPressed)
  }
}
