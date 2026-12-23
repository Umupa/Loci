import SwiftUI

extension View {
  /// The system's Liquid Glass in `shape`; `interactive` glass answers a touch.
  func lociGlass(in shape: some Shape, interactive: Bool = false) -> some View {
    glassEffect(interactive ? .regular.interactive() : .regular, in: shape)
  }
}

/// A round glass button, such as the settings trigger or close button.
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

/// A segmented control on a soft track, its thumb springing to the chosen segment.
struct Segments: View {
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  let names: [String]
  @Binding var chosen: Int
  @Namespace private var thumb

  var body: some View {
    HStack(spacing: 0) {
      ForEach(names.indices, id: \.self) { index in
        Button {
          withAnimation(Motion.spring(reduced: reduceMotion)) { chosen = index }
        } label: {
          Text(verbatim: names[index])
            .font(Typeface.segment)
            .foregroundStyle(index == chosen ? AnyShapeStyle(Ink.ink) : AnyShapeStyle(Ink.inkMuted))
            .lineLimit(1)
            .frame(maxWidth: .infinity)
            .frame(height: 30)
            .background {
              if index == chosen {
                RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Ink.segmentThumb)
                  .overlay {
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                      .strokeBorder(
                        LinearGradient(colors: [Ink.rim.dark, .clear], startPoint: .top, endPoint: .center),
                        lineWidth: Metrics.hairline)
                  }
                  .shadow(color: .black.opacity(0.14), radius: 3, y: 1.5)
                  .matchedGeometryEffect(id: "thumb", in: thumb)
              }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .pointerHighlight()
        .accessibilityAddTraits(index == chosen ? .isSelected : [])
      }
    }
    .padding(3)
    .background(Ink.nestVeil, in: .rect(cornerRadius: 14, style: .continuous))
    .sensoryFeedback(.selection, trigger: chosen)
  }
}
