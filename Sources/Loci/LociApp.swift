import LociUI
import SwiftUI

@main
struct LociApp: App {
  @NSApplicationDelegateAdaptor private var delegate: LociAppDelegate
  @State private var launch: Launch

  init() {
    let launch = Launch()
    _launch = State(initialValue: launch)
    delegate.updates = launch.updater
    delegate.cards.watch(launch.host)
  }

  var body: some Scene {
    WindowGroup(id: MainWindow.id) {
      switch launch.state {
      case .running:
        RootView(
          folder: launch.folder, machines: launch.machines, updates: launch.updater, signIns: launch.signIns,
          reset: DataReset { [launch] in await launch.reset() }, feedback: launch.feedback,
          talkShown: launch.talkShown
        )
        .id(launch.generation)
        .resetFailure($launch.resetFailure)
        .openingFiles(delegate.opened)
        .openingCardNotifications(delegate.cards)
        .returningFromSignIns(launch.signInReturns)
      case .problem(let problem):
        StartupProblemView(problem: problem, rebuild: launch.rebuild)
          .onAppear(perform: launch.interfaceShown)
      }
    }
    .windowStyle(.hiddenTitleBar)
    .commands { LociCommands() }

    MenuBarExtra {
      MenuBarPanel(companion: launch.companion)
    } label: {
      MenuBarGlyph(companion: launch.companion)
        .openingCardNotifications(delegate.cards)
    }
    .menuBarExtraStyle(.window)

    Window(Text(AppUpdateWindow.title), id: AppUpdateWindow.id) {
      AppUpdateWindow(updates: launch.updater)
    }
    .defaultLaunchBehavior(.suppressed)
    .restorationBehavior(.disabled)
    .windowResizability(.contentSize)
    .commandsRemoved()
  }
}
