import LociModel
import SwiftUI

/// The window the keyboard's commands act on: its frame's state, the Mac behind it, and whether that Mac can
/// take changes now.
struct MobileTarget {
  let shell: MobileShell
  let host: any LociModel.Host
  let offline: Bool
}

extension FocusedValues {
  @Entry var mobileTarget: MobileTarget?
}

/// The keyboard's commands, shown in the iPad's menu bar and in the list that holding ⌘ brings up. The app adds
/// them to its window group; each acts on the window in front.
public struct MobileCommands: Commands {
  @FocusedValue(\.mobileTarget) private var target

  public init() {}

  public var body: some Commands {
    CommandGroup(replacing: .newItem) {
      Button(.mobile("command.newConversation")) {
        guard let target else { return }
        let conversation = target.shell.conversation
        Task { _ = try? await target.host.run(StartOver(in: conversation)) }
      }
      .keyboardShortcut("n")
      .disabled(target?.offline != false)
      Button(.mobile("panel.new")) {
        target?.shell.show(.home)
        target?.shell.newPanel()
      }
      .keyboardShortcut("n", modifiers: [.command, .shift])
      .disabled(target?.offline != false)
    }
    CommandMenu(Text(.mobile("menu.go"))) {
      ForEach(Array(MobileTab.allCases.enumerated()), id: \.offset) { index, tab in
        Button(tab.name) { target?.shell.show(tab) }
          .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")))
      }
      Button(.mobile("library.search")) { target?.shell.search() }
        .keyboardShortcut("f")
      Divider()
      Button(.mobile("project.back")) { target?.shell.back() }
        .keyboardShortcut("[")
      Button(.mobile("command.putAway")) { target?.shell.putAway() }
        .keyboardShortcut(.cancelAction)
        .disabled(target?.shell.canPutAway != true)
      Button(.mobile("command.refresh")) { target?.shell.refreshRequest += 1 }
        .keyboardShortcut("r")
        .disabled(target?.offline != false)
    }
    CommandMenu(Text(.mobile("menu.talk"))) {
      Button(.mobile("command.write")) { target?.shell.focusRequest += 1 }
        .keyboardShortcut("l")
      Button(.mobile("composer.stop")) {
        guard let target else { return }
        let conversation = target.shell.conversation
        Task { _ = try? await target.host.run(StopTurn(in: conversation)) }
      }
      .keyboardShortcut(".")
      .disabled(target?.offline != false)
    }
  }
}
