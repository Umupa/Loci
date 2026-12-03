import LociGlance
import LociModel
import SwiftUI

/// The first screen of a phone with no Mac. It looks for Macs on this network first: a Mac found rises as a card,
/// and choosing it pairs by the code the phone and the Mac both show (`FindingMacs`). With none found in a few
/// seconds, or no leave to look, the camera takes over: scanning the code a Mac shows in 「添加 iPhone」 pairs with
/// that Mac, while a small icon at the top keeps looking. Pasting the invite link does the same, and is the way in
/// when the camera cannot scan. Once paired, the app moves on to `MobileRoot`. Opened to pair another Mac, a
/// button at the top closes it.
public struct PairingScreen<Viewfinder: View>: View {
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  let camera: Camera<Viewfinder>
  let clipboard: @MainActor () -> String?
  let look: PairingLook
  let close: (() -> Void)?
  @Binding var holding: Bool
  @State private var attempt: PairingAttempt
  @State private var finding: FirstPairing
  @State private var access: CameraAccess
  @State private var pairingTask: Task<Void, Never>?

  /// `clipboard` reads the text the person copied, when they tap to paste it. `holding` is true while a Mac just
  /// paired by its code is shown, so the app waits for it before moving on. `close`, when there is one, leaves
  /// without pairing. `look` is for a gallery of the screens.
  public init(
    machines: any PairedMachines, camera: Camera<Viewfinder>, clipboard: @escaping @MainActor () -> String?,
    holding: Binding<Bool> = .constant(false), close: (() -> Void)? = nil, look: PairingLook = PairingLook()
  ) {
    self.camera = camera
    self.clipboard = clipboard
    self.close = close
    self.look = look
    _holding = holding
    _attempt = State(initialValue: PairingAttempt(machines: machines))
    _finding = State(initialValue: FirstPairing(machines: machines, patience: look.patience))
    _access = State(initialValue: camera.access)
  }

  public var body: some View {
    ZStack {
      if finding.stage == .scanning {
        Group {
          if access == .ready {
            scanning
          } else {
            withoutCamera
          }
        }
        .overlay(alignment: .top) { StillLooking().padding(.top, 8) }
        .task {
          if access == .notAsked { access = await camera.request() }
        }
        .transition(.opacity)
      } else {
        FindingMacs(
          pairing: finding, choose: choose, giveUp: giveUp, scan: finding.scan,
          paste: {
            finding.scan()
            paste()
          }
        )
        .transition(.opacity)
      }
    }
    .overlay(alignment: .topLeading) {
      if let close {
        GlassCircleButton(symbol: "xmark", label: .mobile("hub.close"), action: close)
          .padding(.horizontal, Metrics.gutter)
          .padding(.top, 8)
      }
    }
    .animation(Motion.glide(reduced: reduceMotion), value: finding.stage == .scanning)
    .task { await finding.look() }
    .onChange(of: finding.nearby) { _, found in
      if look.choosesFirst, pairingTask == nil, let first = found.first { choose(first) }
    }
    .onChange(of: finding.holding, initial: true) { _, now in holding = now }
    .task(id: finding.stage) {
      guard case .paired = finding.stage else { return }
      try? await Task.sleep(for: .seconds(1.1))
      if !Task.isCancelled { finding.letGo() }
    }
  }

  private func choose(_ mac: NearbyMac) {
    pairingTask?.cancel()
    pairingTask = Task { await finding.pair(with: mac) }
  }

  private func giveUp() {
    pairingTask?.cancel()
    pairingTask = nil
  }

  private var scanning: some View {
    ZStack {
      Color.black.ignoresSafeArea()
      camera.viewfinder { code in Task { await attempt.scanned(code) } }
        .ignoresSafeArea()
        .accessibilityLabel(Text(.pairing("pairing.viewfinder")))
      ScanFrame(connecting: attempt.state == .connecting)
      VStack(spacing: Metrics.gap) {
        Spacer()
        problem
        PasteInvite(prominent: false, action: paste)
      }
      .padding(.horizontal, Metrics.gutter)
      .padding(.bottom, Metrics.gutter)
    }
    .environment(\.colorScheme, .dark)
  }

  private var withoutCamera: some View {
    ZStack {
      Backdrop()
      VStack(spacing: Metrics.gap) {
        Image(systemName: "qrcode.viewfinder")
          .font(.system(size: 56, weight: .light))
          .foregroundStyle(Ink.inkFaint)
          .padding(.bottom, Metrics.gap)
        problem
        if attempt.state == .connecting {
          ProgressView().frame(height: Metrics.chrome)
        } else {
          PasteInvite(prominent: true, action: paste)
        }
        if access == .denied {
          Button(action: camera.openSettings) {
            Text(.pairing("pairing.allowCamera")).font(Typeface.label)
          }
          .buttonStyle(.plain)
          .foregroundStyle(Ink.accentInk)
          .frame(height: Metrics.chrome)
        }
      }
      .padding(.horizontal, Metrics.gutter)
    }
  }

  private func paste() {
    let text = clipboard() ?? ""
    Task { await attempt.pasted(text) }
  }

  @ViewBuilder private var problem: some View {
    if case .failed(let problem) = attempt.state {
      Text(problem.sentence)
        .font(Typeface.label)
        .foregroundStyle(Ink.ink)
        .multilineTextAlignment(.center)
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .lociGlass(in: .capsule)
        .transition(.opacity)
    }
  }
}

/// How the pairing screen starts in a gallery of its screens: how long it looks before turning to the scanner, and
/// whether it chooses the first Mac it finds.
public struct PairingLook {
  public var patience: Duration
  public var choosesFirst: Bool

  public init(patience: Duration = .seconds(4), choosesFirst: Bool = false) {
    self.patience = patience
    self.choosesFirst = choosesFirst
  }
}

/// Loci's icon small at the top of the viewfinder, and three dots that hop while Macs are still looked for.
private struct StillLooking: View {
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    HStack(spacing: 10) {
      LociIcon()
        .frame(width: 36, height: 36)
        .clipShape(.rect(cornerRadius: 9, style: .continuous))
      TimelineView(.animation(paused: reduceMotion)) { timeline in
        HStack(spacing: 3) {
          ForEach(0..<3, id: \.self) { dot in
            let lift = reduceMotion ? 0 : Self.lift(timeline.date, dot: dot)
            Circle()
              .fill(lift > 0.5 ? AnyShapeStyle(Ink.accent) : AnyShapeStyle(Ink.inkFaint))
              .frame(width: 4, height: 4)
              .offset(y: -3 * lift)
          }
        }
      }
    }
    .accessibilityHidden(true)
  }

  /// How high a dot is, from 0 to 1 and back once every 1.2 seconds, each a little after the one before.
  static func lift(_ date: Date, dot: Int) -> Double {
    let turns = (date.timeIntervalSinceReferenceDate - Double(dot) * 0.15) / 1.2
    let phase = turns - turns.rounded(.down)
    return 1 - abs(phase * 2 - 1)
  }
}

/// 「粘贴邀请链接」: amber when it is the way in, glass over the camera.
private struct PasteInvite: View {
  let prominent: Bool
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      Label {
        Text(.pairing("pairing.paste"))
      } icon: {
        Image(systemName: "doc.on.clipboard")
      }
      .font(Typeface.label)
      .foregroundStyle(prominent ? AnyShapeStyle(Ink.onAccent) : AnyShapeStyle(Ink.ink))
      .padding(.horizontal, 24)
      .frame(height: Metrics.composer)
      .background {
        if prominent { Capsule(style: .circular).fill(Ink.accent) }
      }
      .contentShape(.capsule)
    }
    .buttonStyle(.plain)
    .lociGlass(in: Capsule(style: .circular), interactive: true)
  }
}
