import LociModel
import SwiftUI

/// The window the keyboard's commands act on: its frame's state.
struct MobileTarget {
  let shell: MobileShell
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
    CommandMenu(Text(.mobile("menu.go"))) {
      Button(.mobile("library.search")) { target?.shell.search() }
        .keyboardShortcut("f")
      Button(.mobile("hub.open")) { target?.shell.openHub() }
        .keyboardShortcut(",")
      Divider()
      Button(.mobile("project.back")) { target?.shell.back() }
        .keyboardShortcut("[")
      Button(.mobile("command.putAway")) { target?.shell.putAway() }
        .keyboardShortcut(.cancelAction)
        .disabled(target?.shell.canPutAway != true)
    }
  }
}
