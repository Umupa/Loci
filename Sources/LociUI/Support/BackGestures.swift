import AppKit
import SwiftUI
import WebKit

/// Goes back with the mouse's back button or a swipe to the right on the trackpad, as Safari does, anywhere in
/// its window but over what scrolls sideways or a web page with a way back of its own. `nil` hears nothing.
struct BackGestures: NSViewRepresentable {
  let back: (@MainActor () -> Void)?

  func makeNSView(context: Context) -> BackGestureMonitor {
    BackGestureMonitor()
  }

  func updateNSView(_ view: BackGestureMonitor, context: Context) {
    view.back = back
  }
}

/// Which way a swipe goes, from its first movement.
enum SwipeWay: Equatable {
  case back, forward, along

  /// `nil` until the fingers have moved. `inverted` is natural scrolling, where the content follows the fingers.
  init?(dx: CGFloat, dy: CGFloat, inverted: Bool) {
    guard dx != 0 || dy != 0 else { return nil }
    guard abs(dx) > abs(dy) else {
      self = .along
      return
    }
    self = (dx > 0) == inverted ? .back : .forward
  }
}

final class BackGestureMonitor: NSView {
  var back: (@MainActor () -> Void)?
  private var monitor: Any?
  /// The scroll under way has been looked at: it went back, or on to what is under the pointer.
  private var looked = false

  /// The mouse's back button.
  private static let mouseBack = 3

  override func hitTest(_ point: NSPoint) -> NSView? {
    nil
  }

  override func viewDidMoveToWindow() {
    super.viewDidMoveToWindow()
    stop()
    guard window != nil else { return }
    monitor = NSEvent.addLocalMonitorForEvents(matching: [.otherMouseUp, .swipe, .scrollWheel]) { [weak self] event in
      guard let self, event.window === self.window, self.handle(event) else { return event }
      return nil
    }
  }

  private func stop() {
    if let monitor { NSEvent.removeMonitor(monitor) }
    monitor = nil
  }

  private func handle(_ event: NSEvent) -> Bool {
    guard let back else { return false }
    switch event.type {
    case .otherMouseUp where event.buttonNumber == Self.mouseBack:
      back()
      return true
    case .swipe where event.deltaX > 0 && !hasWayBackOfItsOwn(under: event):
      back()
      return true
    case .scrollWheel:
      return trackSwipe(event, back: back)
    default:
      return false
    }
  }

  /// Follows a two-finger swipe to the right where the system turns pages that way, going back once it is
  /// carried through.
  private func trackSwipe(_ event: NSEvent, back: @escaping @MainActor () -> Void) -> Bool {
    if event.phase == .began { looked = false }
    guard !looked, event.momentumPhase.isEmpty, event.phase == .began || event.phase == .changed,
      let way = SwipeWay(
        dx: event.scrollingDeltaX, dy: event.scrollingDeltaY, inverted: event.isDirectionInvertedFromDevice)
    else { return false }
    looked = true
    guard way == .back, NSEvent.isSwipeTrackingFromScrollEventsEnabled, !hasWayBackOfItsOwn(under: event) else {
      return false
    }
    event.trackSwipeEvent(options: [.lockDirection, .clampGestureAmount], dampenAmountThresholdMin: 0, max: 1) {
      _, phase, _, _ in
      if phase == .ended { MainActor.assumeIsolated { back() } }
    }
    return true
  }

  /// Whether what is under the pointer takes a sideways swipe itself: it scrolls sideways, or is a web page that
  /// goes back by itself.
  private func hasWayBackOfItsOwn(under event: NSEvent) -> Bool {
    guard let content = window?.contentView else { return false }
    var view = content.hitTest(content.convert(event.locationInWindow, from: nil))
    while let shown = view {
      if let web = shown as? WKWebView, web.allowsBackForwardNavigationGestures { return true }
      if let scroll = shown as? NSScrollView, let document = scroll.documentView,
        document.frame.width > scroll.contentView.bounds.width + 1
      {
        return true
      }
      view = shown.superview
    }
    return false
  }
}
