import AppKit
import LociModel
import SwiftUI

/// The pictures of one message, opened over the window at one of them.
struct PictureShow: Equatable {
  let pictures: [ChatPicture]
  let conversation: ConversationRef
  let at: Int
}

/// Opens pictures over the window.
struct ShowPictures {
  let action: @MainActor (PictureShow) -> Void

  @MainActor func callAsFunction(_ show: PictureShow) {
    action(show)
  }
}

extension EnvironmentValues {
  /// Set by the window; without it, a picture in a message opens nothing.
  @Entry var showPictures: ShowPictures?
}

extension View {
  /// Lets the pictures in the conversations below open over the whole of this view; `opened` starts it open,
  /// for a snapshot.
  func showingPictures(opened: PictureShow? = nil) -> some View {
    modifier(ShowingPictures(shown: opened))
  }
}

private struct ShowingPictures: ViewModifier {
  @State var shown: PictureShow?
  @State private var cache = ChatPictureCache()

  func body(content: Content) -> some View {
    content
      .environment(\.showPictures, ShowPictures { shown = $0 })
      .environment(\.chatPictures, cache)
      .overlay {
        if let shown {
          PictureViewer(show: shown) { self.shown = nil }
            .environment(\.chatPictures, cache)
        }
      }
  }
}

/// A picture over the blurred window, grown out of where it sat in the message and shrinking back there when it
/// closes. With several, a row of them sits at the foot, the arrow keys go from one to the next.
private struct PictureViewer: View {
  let show: PictureShow
  let close: () -> Void
  @Environment(\.flights) private var flights
  @Environment(\.reducesMotion) private var reduceMotion
  @State private var index: Int
  @State private var open = false
  @State private var step = 1

  init(show: PictureShow, close: @escaping () -> Void) {
    self.show = show
    self.close = close
    _index = State(initialValue: show.at)
  }

  var body: some View {
    GeometryReader { space in
      let window = space.frame(in: .global)
      let target = fitted(show.pictures[index], in: space.size)
      let from = origin(in: window) ?? target
      let frame = open ? target : from
      ZStack(alignment: .topLeading) {
        Rectangle().fill(.ultraThinMaterial).overlay(Palette.canvas.opacity(0.45))
          .opacity(open ? 1 : 0)
          .contentShape(Rectangle())
          .onTapGesture(perform: dismiss)
        ChatPictureImage(picture: show.pictures[index], conversation: show.conversation, fit: .fit)
          .frame(width: frame.width, height: frame.height)
          .clipShape(RoundedRectangle(cornerRadius: open ? 14 : 16, style: .continuous))
          .shadow(color: .black.opacity(open ? 0.32 : 0), radius: 40, y: 24)
          .id(index)
          .transition(
            .asymmetric(
              insertion: .opacity.combined(with: .offset(x: 40 * CGFloat(step))),
              removal: .opacity.combined(with: .offset(x: -40 * CGFloat(step))))
          )
          .position(x: frame.midX, y: frame.midY)
          .allowsHitTesting(false)
        chrome(in: space.size).opacity(open ? 1 : 0)
      }
    }
    .ignoresSafeArea()
    .background(WindowKeys(whileTyping: true, handle: key))
    .onAppear {
      withAnimation(reduceMotion ? nil : .spring(response: 0.5, dampingFraction: 0.82)) { open = true }
    }
    .accessibilityAddTraits(.isModal)
  }

  @ViewBuilder private func chrome(in size: CGSize) -> some View {
    ZStack {
      ViewerButton(symbol: Symbols.cancel, label: .loci("conversation.closePicture"), action: dismiss)
        .position(x: size.width - 36, y: 36)
      if show.pictures.count > 1 {
        ViewerButton(symbol: Symbols.back, label: .loci("conversation.previousPicture")) { go(index - 1) }
          .position(x: 40, y: size.height / 2)
          .opacity(index > 0 ? 1 : 0.3)
        ViewerButton(symbol: Symbols.forward, label: .loci("conversation.nextPicture")) { go(index + 1) }
          .position(x: size.width - 40, y: size.height / 2)
          .opacity(index < show.pictures.count - 1 ? 1 : 0.3)
        strip.position(x: size.width / 2, y: size.height - 50).offset(y: open ? 0 : 16)
      }
    }
  }

  private var strip: some View {
    HStack(spacing: 6) {
      ForEach(Array(show.pictures.enumerated()), id: \.element.id) { place, picture in
        Button {
          go(place)
        } label: {
          ChatPictureImage(picture: picture, conversation: show.conversation)
            .frame(width: 44, height: 44)
            .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
            .overlay {
              RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(Palette.accent, lineWidth: place == index ? 2 : 0)
            }
            .opacity(place == index ? 1 : 0.55)
        }
        .buttonStyle(PressStyle())
      }
    }
    .padding(6)
    .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(.regularMaterial))
    .overlay(
      RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Palette.lineStrong, lineWidth: Size.hairline)
    )
    .shadow(color: .black.opacity(0.18), radius: 14, y: 8)
  }

  /// As large as the window allows, leaving room around it and for the row at the foot.
  private func fitted(_ picture: ChatPicture, in size: CGSize) -> CGRect {
    let room = CGSize(
      width: max(size.width - 160, 120), height: max(size.height - (show.pictures.count > 1 ? 200 : 120), 120))
    let scale = min(room.width / CGFloat(max(picture.width, 1)), room.height / CGFloat(max(picture.height, 1)), 2)
    let width = CGFloat(picture.width) * scale
    let height = CGFloat(picture.height) * scale
    let lift: CGFloat = show.pictures.count > 1 ? 24 : 0
    return CGRect(x: (size.width - width) / 2, y: (size.height - height) / 2 - lift, width: width, height: height)
  }

  /// Where the picture shown sits in its message, in this view's space.
  private func origin(in window: CGRect) -> CGRect? {
    flights?.frame(of: .chatPicture(show.pictures[index].id)).map { $0.offsetBy(dx: -window.minX, dy: -window.minY) }
  }

  private func go(_ next: Int) {
    guard show.pictures.indices.contains(next), next != index else { return }
    step = next > index ? 1 : -1
    withAnimation(reduceMotion ? nil : .spring(response: 0.38, dampingFraction: 0.86)) { index = next }
  }

  private func dismiss() {
    withAnimation(reduceMotion ? nil : .spring(response: 0.42, dampingFraction: 0.9)) {
      open = false
    } completion: {
      close()
    }
  }

  private func key(_ event: NSEvent) -> Bool {
    switch event.keyCode {
    case 53, 49: dismiss()
    case 123: go(index - 1)
    case 124: go(index + 1)
    default: return false
    }
    return true
  }
}

/// A round glass button floating over the viewer.
private struct ViewerButton: View {
  let symbol: String
  let label: LocalizedStringResource
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      Image(systemName: symbol)
        .font(.system(size: 14, weight: .semibold))
        .foregroundStyle(Palette.ink)
        .frame(width: 36, height: 36)
        .background(Circle().fill(.regularMaterial))
        .overlay(Circle().strokeBorder(Palette.lineStrong, lineWidth: Size.hairline))
        .shadow(color: .black.opacity(0.14), radius: 10, y: 5)
    }
    .buttonStyle(PressStyle())
    .help(Text(label))
    .accessibilityLabel(Text(label))
  }
}
