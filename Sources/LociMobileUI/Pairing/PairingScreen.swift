import LociGlance
import LociModel
import SwiftUI

/// The first screen of a phone with no Mac: the camera fills it, and scanning the code a Mac shows in
/// 「添加 iPhone」 pairs with that Mac. Pasting the invite link does the same, and is the way in when the
/// camera cannot scan. Once paired, the app moves on to `MobileRoot`.
public struct PairingScreen<Viewfinder: View>: View {
  let camera: Camera<Viewfinder>
  let clipboard: @MainActor () -> String?
  @State private var attempt: PairingAttempt
  @State private var access: CameraAccess

  /// `clipboard` reads the text the person copied, when they tap to paste it.
  public init(
    machines: any PairedMachines, camera: Camera<Viewfinder>, clipboard: @escaping @MainActor () -> String?
  ) {
    self.camera = camera
    self.clipboard = clipboard
    _attempt = State(initialValue: PairingAttempt(machines: machines))
    _access = State(initialValue: camera.access)
  }

  public var body: some View {
    Group {
      if access == .ready {
        scanning
      } else {
        withoutCamera
      }
    }
    .task {
      if access == .notAsked { access = await camera.request() }
    }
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
