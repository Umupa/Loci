import AppKit
import SwiftUI

/// Moves the window's close, minimize and zoom buttons level with the top bar, `leading` from the window's edge, keeping the system's spacing between them. AppKit puts them back
/// whenever it lays out the title bar, so they are moved again after every layout and resize.
struct WindowButtons: NSViewRepresentable {
  let leading: CGFloat

  func makeNSView(context: Context) -> WindowButtonsAnchor {
    WindowButtonsAnchor(leading: leading)
  }

  func updateNSView(_ view: WindowButtonsAnchor, context: Context) {
    view.leading = leading
    view.place()
  }
}

final class WindowButtonsAnchor: NSView {
  var leading: CGFloat
  private var observers: [NSObjectProtocol] = []
  private static let kinds: [NSWindow.ButtonType] = [.closeButton, .miniaturizeButton, .zoomButton]

  init(leading: CGFloat) {
    self.leading = leading
    super.init(frame: .zero)
  }

  required init?(coder: NSCoder) {
    return nil
  }

  override func hitTest(_ point: NSPoint) -> NSView? {
    nil
  }

  override func viewDidMoveToWindow() {
    super.viewDidMoveToWindow()
    for observer in observers { NotificationCenter.default.removeObserver(observer) }
    observers = []
    guard let window else { return }
    let names: [Notification.Name] = [
      NSWindow.didResizeNotification, NSWindow.didEndLiveResizeNotification, NSWindow.didExitFullScreenNotification,
      NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification,
    ]
    observers = names.map { name in
      NotificationCenter.default.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in
        MainActor.assumeIsolated { self?.place() }
      }
    }
    place()
  }

  override func layout() {
    super.layout()
    place()
  }

  /// Puts the buttons in place, measuring the system's spacing from where it put them.
  func place() {
    guard let window, !window.styleMask.contains(.fullScreen) else { return }
    let buttons = Self.kinds.compactMap { window.standardWindowButton($0) }
    guard buttons.count == Self.kinds.count, let bar = buttons[0].superview else { return }
    let spacing = buttons[1].frame.minX - buttons[0].frame.minX
    guard spacing > 0 else { return }
    for (index, button) in buttons.enumerated() {
      let top = Size.windowBarCenterY - button.frame.height / 2
      let y = bar.isFlipped ? top : bar.bounds.height - top - button.frame.height
      let origin = CGPoint(x: leading + CGFloat(index) * spacing, y: y)
      if button.frame.origin != origin { button.setFrameOrigin(origin) }
    }
  }
}
