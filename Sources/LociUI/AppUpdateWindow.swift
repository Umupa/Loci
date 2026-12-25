import LociModel
import SwiftUI

public struct AppUpdateWindow: View {
  public static let id = "app-update"
  public static var title: LocalizedStringResource { .loci("update.check") }

  private let updates: any Updates
  private let version: String
  @State private var status = Status.checking
  @State private var attempt = 0

  private enum Status {
    case checking
    case checked(AppUpdate)
    case failed(UpdateCheckError)
  }

  public init(updates: any Updates) {
    self.init(updates: updates, version: AppVersion(of: .main).number)
  }

  init(updates: any Updates, version: String) {
    self.updates = updates
    self.version = version
  }

  public var body: some View {
    VStack(alignment: .leading, spacing: Spacing.m) {
      VStack(alignment: .leading, spacing: Spacing.xs) {
        Text(.loci("update.version \(shownVersion)"))
          .font(Typography.title)
        progress
      }
      if !changes.isEmpty { ReleaseChanges(notes: changes) }
      actions
    }
    .padding(Spacing.l)
    .frame(width: changes.isEmpty ? 360 : Self.wide, alignment: .leading)
    .frame(minHeight: 112, alignment: .topLeading)
    .fixedSize(horizontal: false, vertical: true)
    .foregroundStyle(Palette.ink)
    .background(Palette.canvas)
    .animation(.smooth(duration: 0.3), value: phase)
    .task(id: attempt) { await check() }
  }

  /// How wide the window is while it lists changes.
  static let wide: CGFloat = 480

  /// The release found, or the version running while there is none.
  private var shownVersion: String { release?.version.description ?? version }

  private var release: AppRelease? {
    guard case .checked(let state) = status else { return nil }
    return Self.release(in: state)
  }

  @ViewBuilder private var progress: some View {
    switch status {
    case .checking:
      HStack(spacing: Spacing.xs) {
        ProgressView().controlSize(.mini)
        Note(.loci("update.checking"))
      }
    case .failed(.unsupported):
      Note(.loci("update.unsupported"))
    case .failed(.misplaced), .checked(.misplaced):
      Note(.loci("update.misplaced"))
    case .failed(.unavailable):
      Note(.loci("update.checkFailed"))
    case .checked(.current):
      Note(.loci("update.upToDate"), symbol: Symbols.done)
    case .checked(.downloading(_, let share)):
      DownloadBar(share: share)
    case .checked(.ready):
      Note(.loci("update.downloaded"), symbol: Symbols.done)
    case .checked(.waiting(_, let busy)):
      Note(UpdateWords.waiting(for: busy), symbol: Symbols.waiting)
    case .checked(.failed(_, let failure)):
      Note(UpdateWords.failed(failure), symbol: Symbols.attention)
    }
  }

  @ViewBuilder private var actions: some View {
    switch status {
    case .checking, .failed(.unsupported), .failed(.misplaced), .checked(.misplaced), .checked(.downloading):
      EmptyView()
    case .failed(.unavailable):
      action(.loci("job.retry"), primary: true) { attempt += 1 }
    case .checked(.current):
      action(Self.title, primary: false) { attempt += 1 }
    case .checked(.ready):
      action(.loci("update.ready"), primary: true) { Task { await updates.restart() } }
    case .checked(.waiting):
      action(.loci("update.now"), primary: true) { Task { await updates.restart() } }
    case .checked(.failed):
      action(.loci("job.retry"), primary: true) { Task { await updates.retry() } }
    }
  }

  /// Which of the window's looks is showing, so moving between them animates.
  private var phase: Int {
    switch status {
    case .checking: 0
    case .failed: 1
    case .checked(.downloading): 2
    case .checked: 3
    }
  }

  private var changes: [ReleaseNotes] {
    guard case .checked(let state) = status else { return [] }
    return Self.changes(in: state, running: version)
  }

  /// What changed in every version between the one running and the release `state` found.
  static func changes(in state: AppUpdate, running version: String) -> [ReleaseNotes] {
    guard let running = ReleaseVersion(version) else { return [] }
    return release(in: state)?.changes(since: running) ?? []
  }

  private static func release(in state: AppUpdate) -> AppRelease? {
    switch state {
    case .downloading(let release, _), .ready(let release), .waiting(let release, _), .failed(let release, _):
      release
    case .current, .misplaced: nil
    }
  }

  @ViewBuilder
  private func action(_ title: LocalizedStringResource, primary: Bool, perform: @escaping () -> Void) -> some View {
    Group {
      if primary {
        Button(action: perform) { Text(title) }
          .buttonStyle(AmberButtonStyle())
      } else {
        Button(action: perform) { Text(title) }
          .buttonStyle(QuietButtonStyle())
      }
    }
    .keyboardShortcut(.defaultAction)
    .frame(maxWidth: .infinity, alignment: .trailing)
  }

  private func check() async {
    status = .checking
    do {
      try await updates.check()
    } catch {
      if !Task.isCancelled { status = .failed(error) }
      return
    }
    guard !Task.isCancelled else { return }
    for await next in updates.states() { status = .checked(next) }
  }
}

/// A line under the version saying where the update stands, with a mark for how it stands.
private struct Note: View {
  let words: LocalizedStringResource
  let symbol: String?

  init(_ words: LocalizedStringResource, symbol: String? = nil) {
    self.words = words
    self.symbol = symbol
  }

  var body: some View {
    HStack(spacing: Spacing.xxs + 2) {
      if let symbol {
        Image(systemName: symbol)
          .font(.system(size: 11, weight: .semibold))
          .foregroundStyle(symbol == Symbols.done ? Palette.ink : Palette.inkMuted)
      }
      Text(words)
    }
    .font(Typography.body)
    .foregroundStyle(Palette.inkMuted)
  }
}

/// How much of the new version has arrived: a bar in the accent and the share as a number beside it.
private struct DownloadBar: View {
  let share: Fraction?

  var body: some View {
    HStack(spacing: Spacing.s) {
      Group {
        if let share {
          ProgressView(value: share.value)
        } else {
          ProgressView().progressViewStyle(.linear)
        }
      }
      .tint(Palette.Active.fill)
      Text(share.map { $0.value.formatted(.percent.precision(.fractionLength(0))) } ?? "")
        .font(Typography.caption.monospacedDigit())
        .foregroundStyle(Palette.inkMuted)
        .frame(width: 34, alignment: .trailing)
        .contentTransition(.numericText())
    }
    .padding(.top, Spacing.xxs)
  }
}
