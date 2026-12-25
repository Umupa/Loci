import AppKit
import LociModel
import SwiftUI

/// The content of a Loci window: one Mac's data at a time, and switching between the Macs paired with this one.
///
/// Each Mac gets a window of its own state, so nothing of the Mac left behind is ever shown for the next one,
/// and each reopens where it was left.
public struct RootView: View {
  private let machines: any Machines
  private let memory: @MainActor (MachineID?) -> WindowMemory
  private let libraryShown: () -> Void
  private let updates: any Updates
  private let reset: DataReset?
  @State private var roster: Roster?
  /// `nil` is this Mac.
  @State private var current: MachineID?
  @State private var menuOpen: Bool
  @State private var sheet: RemoteSheetState?
  @State private var relayRevision = 0
  @State private var requests: [PairingRequest] = []
  @State private var browser: BrowserSession
  @State private var feedback: FeedbackSession
  private let signIns: (any BrowserSignIns)?
  @AppStorage(PaneWidth.sidebar.key) private var sidebarWidth = Double(PaneWidth.sidebar.ideal)

  /// `folder` is the data folder this Mac serves, so each folder reopens where it was left. `libraryShown` runs
  /// when the library first appears. `updates` keeps this copy of Loci up to date, whichever Mac the window shows.
  /// `signIns` are this Mac's other browsers, which the built-in browser can start signed in to, whichever Mac the
  /// window shows. `reset` starts this Mac's Loci over; another Mac's cannot be reset from here. `feedback` takes
  /// what is reported about this Loci, whichever Mac the window shows.
  public init(
    folder: URL, machines: any Machines, updates: any Updates = NoUpdates(), signIns: (any BrowserSignIns)? = nil,
    reset: DataReset? = nil, feedback: any FeedbackDesk = NoFeedbackDesk(), libraryShown: @escaping () -> Void = {}
  ) {
    self.init(
      machines: machines,
      memory: { machine in
        machine.map { .preferences(.standard, remote: $0) } ?? .preferences(.standard, folder: folder)
      }, updates: updates, libraryShown: libraryShown,
      browser: BrowserSession(signIns: signIns, startSites: StartSites(defaults: .standard)),
      signIns: signIns,
      reset: reset, feedback: FeedbackSession(desk: feedback, defaults: .standard))
  }

  /// Opens each Mac where `memory` says it was last. `current`, `menuOpen` and `sheet` start the window
  /// part way through, for a snapshot.
  init(
    machines: any Machines, memory: @escaping @MainActor (MachineID?) -> WindowMemory,
    updates: any Updates = NoUpdates(), libraryShown: @escaping () -> Void = {}, current: MachineID? = nil,
    menuOpen: Bool = false,
    sheet: RemoteSheetState? = nil, browser: BrowserSession = BrowserSession(), signIns: (any BrowserSignIns)? = nil,
    reset: DataReset? = nil, feedback: FeedbackSession = FeedbackSession(desk: NoFeedbackDesk())
  ) {
    self.machines = machines
    self.memory = memory
    self.libraryShown = libraryShown
    self.updates = updates
    _current = State(initialValue: current)
    _menuOpen = State(initialValue: menuOpen)
    _sheet = State(initialValue: sheet)
    _browser = State(initialValue: browser)
    _feedback = State(initialValue: feedback)
    self.signIns = signIns
    self.reset = reset
  }

  public var body: some View {
    ZStack {
      if let roster {
        let shown = roster.all.first { $0.id == current } ?? roster.this
        MachineWindow(
          libraryShown: libraryShown, memory: memory(shown == roster.this ? nil : shown.id).telling(feedback),
          browser: browser
        )
        .id(shown.id)
        .lociHost(machines.open(shown.id))
        .environment(\.machineChoice, choice(roster, shown: shown))
        .environment(\.updates, updates)
        .environment(\.signIns, signIns)
        .environment(\.dataReset, shown == roster.this ? reset : nil)
        .environment(\.feedback, feedback)
        .onChange(of: shown, initial: true) { feedback.machine = shown == roster.this ? nil : shown.name }
      } else {
        Palette.canvas
      }
    }
    .glassMenuLayer(isPresented: $menuOpen) {
      if let roster {
        MachineMenu(roster: roster, current: current ?? roster.this.id, choose: choose, close: { menuOpen = false })
          .frame(width: PaneWidth.sidebar.clamped(sidebarWidth) - Spacing.xs * 2)
          .padding(.leading, Spacing.xs)
          .padding(.bottom, Size.machineMenuLift)
      }
    }
    .overlay { sheets }
    .overlay(alignment: .top) {
      if let notice = feedback.notice {
        FeedbackNoticeView(notice: notice) { feedback.notice = nil }
          .transition(.move(edge: .top).combined(with: .opacity))
      }
    }
    .animation(Motion.standard, value: feedback.notice)
    .overlay {
      if let draft = feedback.draft {
        FeedbackSheet(
          draft: draft, form: feedback.form, keep: feedback.keep, send: feedback.send, cancel: feedback.cancel)
      }
    }
    .task { await feedback.hear() }
    .focusedSceneValue(\.feedback, feedback)
    .task {
      for await next in machines.roster() {
        roster = next
        if let current, next.link(of: current) == nil { show(nil) }
      }
    }
    .task {
      for await waiting in machines.requests() { requests = waiting }
    }
  }

  private func choice(_ roster: Roster, shown: Machine) -> MachineChoice {
    MachineChoice(
      roster: roster, shown: shown, link: roster.link(of: shown.id), menuOpen: menuOpen, openMenu: { menuOpen = true },
      addMac: { sheet = .adding }, addPhone: { sheet = .invitingPhone },
      remove: { machine in Task { await machines.remove(machine) } },
      removePhone: { phone in Task { await machines.remove(phone) } },
      acceptInvite: accept,
      setReach: { reach, machine in Task { await machines.setReach(reach, for: machine) } },
      configureRelay: { sheet = .relay(returnToAdd: false) },
      relayRevision: relayRevision,
      relaySettings: { await machines.relaySettings() },
      setRelaySettings: { (command) async throws(HostError) -> RelaySettings in
        let updated = try await machines.setRelaySettings(command)
        relayRevision += 1
        return updated
      })
  }

  private func choose(_ entry: MachineMenu.Entry) {
    menuOpen = false
    switch entry {
    case .machine(let machine): show(machine == roster?.this.id ? nil : machine)
    case .add: sheet = .adding
    }
  }

  /// Shows another Mac at once, without carrying anything over or animating between the two.
  private func show(_ machine: MachineID?) {
    var instant = Transaction()
    instant.disablesAnimations = true
    withTransaction(instant) { current = machine }
  }

  private func accept(_ invite: Invite) {
    sheet = .joining(invite)
  }

  @ViewBuilder private var sheets: some View {
    if let request = requests.first {
      ApproveSheet(request: request) { allow in Task { await machines.answer(request.id, allow: allow) } }
    } else if let sheet {
      RemoteSheets(sheet: sheet, machines: machines) {
        self.sheet = $0
        relayRevision += 1
      }
    }
  }
}

extension View {
  /// Gives the views inside the host they read from and send commands to.
  public func lociHost(_ host: any LociModel.Host) -> some View {
    environment(\.host, host)
  }
}

public enum MainWindow {
  /// The scene id of the window group.
  public static let id = "main"
}

/// Hands the files the Finder opens with Loci to the window, and puts a downloaded update in place on quitting.
public final class LociAppDelegate: NSObject, NSApplicationDelegate {
  @MainActor public let opened = OpenedFiles()
  @MainActor public var updates: any Updates = NoUpdates()

  @MainActor public func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
    finishUpdate { sender.reply(toApplicationShouldTerminate: true) }
    return .terminateLater
  }

  /// Puts a downloaded update in place, then calls `reply`. Quitting from code happens inside a main-actor job,
  /// and AppKit waits for the reply in a modal loop that runs no other main-actor work while that job lasts, so
  /// the update is put in place off the main actor and the reply arrives as a run loop block.
  @MainActor func finishUpdate(then reply: @escaping @MainActor () -> Void) {
    Self.finish(updates) {
      RunLoop.main.perform(inModes: [.default, .modalPanel, .eventTracking]) { MainActor.assumeIsolated(reply) }
    }
  }

  private nonisolated static func finish(_ updates: any Updates, then reply: @escaping @Sendable () -> Void) {
    Task {
      await updates.finishOnQuit()
      reply()
    }
  }

  @MainActor public func application(_ application: NSApplication, open urls: [URL]) {
    opened.open(urls)
  }
}
