import AppKit
import LociModel
import SwiftUI

/// A round button at the foot of the sidebar that appears once a newer Loci starts downloading by itself, its
/// ring filling as the download does; clicking it then opens the update window. Once downloaded, clicking it
/// restarts into the new copy, or waits while Loci is busy; clicking again while it waits restarts at once.
struct UpdateButton: View {
  @Environment(\.updates) private var updates
  @Environment(\.openWindow) private var openWindow
  @State private var state = AppUpdate.current

  var body: some View {
    HStack(spacing: 0) { UpdateMark(state: state, act: act) }
      .task {
        for await next in updates.states() { state = next }
      }
  }

  private func act() {
    switch state {
    case .failed:
      Task { await updates.retry() }
    case .ready, .waiting:
      Task { await updates.restart() }
    case .downloading:
      openWindow(id: AppUpdateWindow.id)
    case .current, .misplaced:
      break
    }
  }
}

/// How the update button looks in each state.
struct UpdateMark: View {
  let state: AppUpdate
  let act: () -> Void
  @State private var hovering = false

  var body: some View {
    if let symbol {
      Button(action: act) {
        ZStack {
          Circle().fill(amber ? Palette.accent : hovering ? Palette.fillStrong : Palette.fill)
          if case .downloading(_, let share) = state { DownloadRing(share: share) }
          Image(systemName: symbol)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(amber ? Palette.onAccent : downloading ? Palette.inkMuted : Palette.ink)
        }
        .frame(width: Size.updateButton, height: Size.updateButton)
        .contentShape(Circle())
      }
      .buttonStyle(PressStyle())
      .onHover { hovering = $0 }
      .help(Text(title))
      .accessibilityLabel(Text(title))
    }
  }

  /// `nil` while there is nothing to show: no newer release.
  private var symbol: String? {
    switch state {
    case .downloading: Symbols.latest
    case .ready: Symbols.restart
    case .waiting: Symbols.waiting
    case .failed, .misplaced: Symbols.retry
    case .current: nil
    }
  }

  private var amber: Bool {
    switch state {
    case .ready, .waiting: true
    case .current, .downloading, .failed, .misplaced: false
    }
  }

  private var downloading: Bool {
    if case .downloading = state { true } else { false }
  }

  private var title: LocalizedStringResource { UpdateWords.title(of: state) }
}

/// How much of a downloading update has arrived, as an accent arc around the button; a short arc turns while
/// the size is not known yet.
private struct DownloadRing: View {
  let share: Fraction?
  @State private var turned = false

  var body: some View {
    Circle()
      .trim(from: 0, to: share.map { max($0.value, 0.02) } ?? 0.25)
      .stroke(Palette.accent, style: StrokeStyle(lineWidth: 2, lineCap: .round))
      .rotationEffect(.degrees(-90 + (share == nil && turned ? 360 : 0)))
      .padding(1)
      .animation(.smooth, value: share)
      .animation(share == nil ? .linear(duration: 1.2).repeatForever(autoreverses: false) : .default, value: turned)
      .onAppear { turned = true }
  }
}

enum UpdateWords {
  /// What hovering the update button says.
  static func title(of state: AppUpdate) -> LocalizedStringResource {
    switch state {
    case .waiting(_, let busy): waiting(for: busy)
    case .failed(_, let failure): failed(failure)
    case .misplaced: .loci("update.misplaced")
    case .downloading(let release, _): .loci("update.downloading \(release.version.description)")
    case .current, .ready: .loci("update.ready")
    }
  }

  static func failed(_ failure: UpdateFailure) -> LocalizedStringResource {
    switch failure {
    case .download: .loci("update.failedDownload")
    case .checksum: .loci("update.failedChecksum")
    case .signature: .loci("update.failedSignature")
    case .install: .loci("update.failedInstall")
    case .launch: .loci("update.failedLaunch")
    }
  }

  static func waiting(for busy: Busy) -> LocalizedStringResource {
    switch busy {
    case .answering: .loci("update.waitingAnswering")
    case .running: .loci("update.waitingRunning")
    case .library: .loci("update.waitingLibrary")
    }
  }
}

extension EnvironmentValues {
  /// Updating the copy of Loci that is running.
  @Entry var updates: any Updates = NoUpdates()
}
