import LociGlance
import SwiftUI

extension View {
  /// The system's Liquid Glass in `shape`; `interactive` glass answers a touch.
  func lociGlass(in shape: some Shape, interactive: Bool = false) -> some View {
    glassEffect(interactive ? .regular.interactive() : .regular, in: shape)
  }
}

/// A round glass button, such as the 「+」 at the top left.
struct GlassCircleButton: View {
  let symbol: String
  let label: LocalizedStringResource
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      Image(systemName: symbol)
        .font(.system(size: 17, weight: .regular))
        .foregroundStyle(Ink.ink)
        .frame(width: Metrics.chrome, height: Metrics.chrome)
        .contentShape(.circle)
    }
    .buttonStyle(.plain)
    .lociGlass(in: .circle, interactive: true)
    .pointerLift()
    .accessibilityLabel(Text(label))
  }
}
