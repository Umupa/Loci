import SwiftUI

extension View {
  /// Under the pointer, a card rises a little, as the system lifts its own.
  func pointerLift() -> some View {
    #if os(iOS)
      hoverEffect(.lift)
    #else
      self
    #endif
  }

  /// Under the pointer, a row or a small control is washed with the system's highlight.
  func pointerHighlight() -> some View {
    #if os(iOS)
      hoverEffect(.highlight)
    #else
      self
    #endif
  }
}
