import SwiftUI

/// The pictures waiting in a composer, in a row above the field. Each drops in as it is added; pointing at one
/// shows the button that takes it out.
struct TrayStrip: View {
  let tray: PictureTray
  var side: CGFloat = 64
  @Environment(\.reducesMotion) private var reduceMotion

  var body: some View {
    HStack(spacing: Spacing.xs) {
      ForEach(tray.pictures) { picture in
        TrayThumb(picture: picture, side: side, sending: tray.sending) {
          withAnimation(reduceMotion ? nil : Motion.standard) { tray.remove(picture.id) }
        }
        .transition(
          reduceMotion
            ? .opacity
            : .asymmetric(
              insertion: .modifier(active: Landing(on: false), identity: Landing(on: true)),
              removal: .scale(scale: 0.4).combined(with: .opacity)))
      }
    }
    .padding(.top, 6)
    .padding(.trailing, 6)
    .animation(reduceMotion ? nil : Motion.land, value: tray.pictures)
  }
}

/// A thumbnail falling into the tray: from a little above, small and soft, to rest.
private struct Landing: ViewModifier {
  let on: Bool

  func body(content: Content) -> some View {
    content
      .scaleEffect(on ? 1 : 0.5)
      .offset(y: on ? 0 : -10)
      .blur(radius: on ? 0 : 6)
      .opacity(on ? 1 : 0)
  }
}

private struct TrayThumb: View {
  let picture: PictureTray.Picture
  let side: CGFloat
  let sending: Bool
  let remove: () -> Void
  @State private var hovering = false

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: side * 0.22, style: .continuous)
    Image(nsImage: picture.preview)
      .resizable()
      .aspectRatio(contentMode: .fill)
      .frame(width: side, height: side)
      .clipShape(shape)
      .overlay(shape.strokeBorder(Palette.lineStrong, lineWidth: Size.hairline))
      .shadow(color: Palette.warmShadow.opacity(0.16), radius: 5, y: 3)
      .flightMark(.trayPicture(picture.id))
      .overlay(alignment: .topTrailing) {
        if hovering, !sending {
          Button(action: remove) {
            Image(systemName: Symbols.cancel)
              .font(.system(size: 9, weight: .bold))
              .foregroundStyle(.white)
              .frame(width: 20, height: 20)
              .background(Circle().fill(.black.opacity(0.72)))
              .background(Circle().fill(.ultraThinMaterial))
              .overlay(Circle().strokeBorder(Palette.canvas, lineWidth: 1.5))
          }
          .buttonStyle(PressStyle())
          .offset(x: 6, y: -6)
          .transition(.scale(scale: 0.6).combined(with: .opacity))
          .accessibilityLabel(Text(.loci("conversation.removePicture")))
        }
      }
      .animation(Motion.quick, value: hovering)
      .onHover { hovering = $0 }
  }
}

/// A composer lit for a drag holding pictures: it lifts a little, a halo of amber spreads under it, and a bright
/// arc runs round its edge.
struct PictureDropGlow: ViewModifier {
  let lit: Bool
  let cornerRadius: CGFloat
  @Environment(\.reducesMotion) private var reduceMotion

  func body(content: Content) -> some View {
    let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .circular)
    content
      .background {
        if lit {
          shape.fill(Palette.glow).padding(-14).blur(radius: 18).transition(.opacity)
        }
      }
      .overlay {
        if lit {
          TimelineView(.animation(paused: reduceMotion)) { time in
            let turn =
              reduceMotion ? 0 : time.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 2.4) / 2.4
            shape.strokeBorder(
              AngularGradient(
                stops: [
                  .init(color: .clear, location: 0), .init(color: .clear, location: 0.55),
                  .init(color: Palette.accent, location: 0.72), .init(color: Palette.accentGlint, location: 0.76),
                  .init(color: Palette.accent, location: 0.8), .init(color: .clear, location: 0.92),
                ], center: .center, angle: .degrees(turn * 360)),
              lineWidth: 1.5)
          }
          .transition(.opacity)
          .allowsHitTesting(false)
        }
      }
      .scaleEffect(lit && !reduceMotion ? 1.015 : 1)
      .offset(y: lit && !reduceMotion ? -5 : 0)
      .animation(reduceMotion ? nil : Motion.standard, value: lit)
  }
}

extension View {
  /// Fades the conversation back while a drag holding pictures is over it, so the lit composer stands out.
  func dimmedWhilePicturesAreDragged() -> some View {
    modifier(DimmedForPictures())
  }
}

private struct DimmedForPictures: ViewModifier {
  @Environment(\.pictureTray) private var tray

  func body(content: Content) -> some View {
    content.opacity(tray?.dragging == true ? 0.5 : 1)
  }
}
