import LociGlance
import SwiftUI

#if os(iOS)
  import UIKit
#endif

/// An item that slides sideways under the finger, showing what letting go will do: an amber tick on the left,
/// a pin on the right. A slide the section does not allow only gives a little, and does nothing.
struct SlidingItem<Content: View>: View {
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  let pinned: Bool
  let enabled: Bool
  let allowed: (ItemSwipe) -> Bool
  let slid: (ItemSwipe) -> Void
  @ViewBuilder var content: Content
  @State private var offset: CGFloat
  @State private var armed: ItemSwipe?

  init(
    pinned: Bool, enabled: Bool, start: CGFloat = 0, allowed: @escaping (ItemSwipe) -> Bool,
    slid: @escaping (ItemSwipe) -> Void, @ViewBuilder content: () -> Content
  ) {
    self.pinned = pinned
    self.enabled = enabled
    self.allowed = allowed
    self.slid = slid
    self.content = content()
    _offset = State(initialValue: start)
  }

  var body: some View {
    content
      .background(offset == 0 ? AnyShapeStyle(Color.clear) : AnyShapeStyle(Ink.card))
      .offset(x: offset)
      .background { behind }
      .clipShape(.rect(cornerRadius: offset == 0 ? 0 : 14, style: .continuous))
      .sensoryFeedback(.impact(weight: .medium), trigger: armed) { _, now in now != nil }
      .modifier(Sideways(enabled: enabled, changed: move, ended: letGo))
  }

  private var behind: some View {
    let showing: ItemSwipe? = offset > 0 ? .tick : offset < 0 ? .pin : nil
    let lit = showing.map { $0 == ItemSwipe(offset: offset) } ?? false
    return ZStack {
      if showing == .tick {
        HStack {
          Image(systemName: "checkmark").font(.system(size: 17, weight: .bold))
            .foregroundStyle(lit ? AnyShapeStyle(Ink.onAccent) : AnyShapeStyle(Ink.accentInk))
            .padding(.leading, 22)
          Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(lit ? AnyShapeStyle(Ink.accent) : AnyShapeStyle(Ink.fillStrong))
      } else if showing == .pin {
        HStack {
          Spacer(minLength: 0)
          Image(systemName: pinned ? "pin.slash.fill" : "pin.fill").font(.system(size: 16, weight: .semibold))
            .foregroundStyle(lit ? AnyShapeStyle(Ink.card) : AnyShapeStyle(Ink.inkMuted))
            .padding(.trailing, 22)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(lit ? AnyShapeStyle(Ink.ink) : AnyShapeStyle(Ink.fillStrong))
      }
    }
    .animation(Motion.snap(reduced: reduceMotion), value: lit)
  }

  private func move(_ x: CGFloat) {
    let swipe: ItemSwipe = x > 0 ? .tick : .pin
    offset = allowed(swipe) ? x : x * 0.2
    armed = allowed(swipe) ? ItemSwipe(offset: offset) : nil
  }

  private func letGo(_ x: CGFloat) {
    if let swipe = ItemSwipe(offset: x), allowed(swipe) { slid(swipe) }
    armed = nil
    withAnimation(Motion.spring(reduced: reduceMotion)) { offset = 0 }
  }
}

/// A sideways drag that leaves vertical ones to the page and holds the pages still while it runs.
private struct Sideways: ViewModifier {
  let enabled: Bool
  let changed: (CGFloat) -> Void
  let ended: (CGFloat) -> Void

  func body(content: Content) -> some View {
    #if os(iOS)
      if enabled {
        content.gesture(SidewaysPan(changed: changed, ended: ended))
      } else {
        content
      }
    #else
      content
    #endif
  }
}

#if os(iOS)
  /// A pan that only begins when it starts sideways, and that the scroll views around it wait on: a sideways
  /// slide on an item is the item's, not a turn of the page.
  private struct SidewaysPan: UIGestureRecognizerRepresentable {
    let changed: (CGFloat) -> Void
    let ended: (CGFloat) -> Void

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
      let pan = UIPanGestureRecognizer()
      pan.allowedScrollTypesMask = .continuous
      pan.delegate = context.coordinator
      return pan
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator {
      Coordinator()
    }

    func handleUIGestureRecognizerAction(_ pan: UIPanGestureRecognizer, context: Context) {
      let x = pan.translation(in: pan.view).x
      switch pan.state {
      case .began, .changed: changed(x)
      case .ended: ended(x)
      case .cancelled, .failed: ended(0)
      default: break
      }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
      func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
        guard let pan = recognizer as? UIPanGestureRecognizer else { return false }
        let velocity = pan.velocity(in: pan.view)
        return abs(velocity.x) > abs(velocity.y) * 1.2
      }

      func gestureRecognizer(
        _ recognizer: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer
      ) -> Bool {
        other.view is UIScrollView
      }
    }
  }
#endif
