import AppKit
import LociModel
import SwiftUI

/// The person's message: the pictures they sent, on the canvas above the bubble, then the bubble when there are
/// words. While Loci looks at the pictures, a warm light crosses them.
struct AskedRow: View {
  let prompt: Prompt
  let conversation: ConversationRef?
  let scale: TalkScale
  let courseLessons: [Lesson]
  let revealPassage: @MainActor (Locator) -> Void
  let looking: Bool

  init(
    prompt: Prompt, in conversation: ConversationRef?, scale: TalkScale, courseLessons: [Lesson],
    revealPassage: @escaping @MainActor (Locator) -> Void, looking: Bool
  ) {
    self.prompt = prompt
    self.conversation = conversation
    self.scale = scale
    self.courseLessons = courseLessons
    self.revealPassage = revealPassage
    self.looking = looking
  }

  var body: some View {
    VStack(alignment: .trailing, spacing: 6) {
      if let conversation, !prompt.pictures.isEmpty {
        SentPictures(pictures: prompt.pictures, conversation: conversation, scale: scale, looking: looking)
          .frame(maxWidth: .infinity, alignment: .trailing)
      }
      if !prompt.text.isEmpty || prompt.passage != nil || prompt.pictures.isEmpty {
        BubbleRow(speaker: .person, scale: scale) {
          AskedMessage(prompt: prompt, courseLessons: courseLessons, revealPassage: revealPassage)
        }
      }
    }
  }
}

/// The pictures of one message: one as it is, two side by side, more in a slightly fanned stack that spreads
/// out under the pointer. Clicking one opens it over the window.
struct SentPictures: View {
  let pictures: [ChatPicture]
  let conversation: ConversationRef
  let scale: TalkScale
  let looking: Bool
  @Environment(\.showPictures) private var showPictures
  @Environment(\.reducesMotion) private var reduceMotion
  @State private var spread = false

  var body: some View {
    Group {
      switch pictures.count {
      case 1: single
      case 2: pair
      default: stack
      }
    }
    .onHover { hovering in withAnimation(reduceMotion ? nil : Motion.land) { spread = hovering } }
  }

  private var main: Bool { scale == .main }

  private var single: some View {
    let picture = pictures[0]
    let ratio = CGFloat(picture.width) / CGFloat(max(picture.height, 1))
    let widest: CGFloat = main ? 340 : 260
    let tallest: CGFloat = main ? 280 : 220
    let width = min(widest, tallest * ratio)
    return tile(0, corners: .init(main ? 16 : 14), width: width, height: width / ratio)
  }

  private var pair: some View {
    let side: CGFloat = main ? 168 : 128
    let outer: CGFloat = main ? 16 : 14
    return HStack(spacing: 4) {
      tile(
        0, corners: .init(topLeading: outer, bottomLeading: outer, bottomTrailing: 6, topTrailing: 6), width: side,
        height: side)
      tile(
        1, corners: .init(topLeading: 6, bottomLeading: 6, bottomTrailing: outer, topTrailing: outer), width: side,
        height: side)
    }
  }

  private var stack: some View {
    let width: CGFloat = main ? 204 : 164
    let height = width * 0.75
    let shown = Array(pictures.indices.suffix(3))
    let rest: [(x: CGFloat, y: CGFloat, turn: Double)] = [(-44, 2, -7), (-22, -12, 2.5), (0, 6, -1)]
    let open: [(x: CGFloat, y: CGFloat, turn: Double)] = [(-2.1, 4, -3), (-1.05, -6, 1.5), (0, 4, -0.5)]
    return ZStack(alignment: .topTrailing) {
      ForEach(Array(shown.enumerated()), id: \.element) { place, index in
        let lay = shown.count == 3 ? place : place + 1
        let at = spread ? (x: open[lay].x * width * 0.72, y: open[lay].y, turn: open[lay].turn) : rest[lay]
        tile(index, corners: .init(main ? 15 : 13), width: width, height: height)
          .shadow(color: Palette.warmShadow.opacity(0.18), radius: 10, y: 6)
          .scaleEffect(spread ? 0.92 : 1)
          .rotationEffect(.degrees(at.turn))
          .offset(x: at.x, y: at.y)
      }
    }
    .frame(width: width + 64, height: height + 40, alignment: .topTrailing)
    .padding(.top, 8)
  }

  private func tile(_ index: Int, corners: RectangleCornerRadii, width: CGFloat, height: CGFloat) -> some View {
    let picture = pictures[index]
    let shape = UnevenRoundedRectangle(cornerRadii: corners, style: .continuous)
    return Button {
      showPictures?(PictureShow(pictures: pictures, conversation: conversation, at: index))
    } label: {
      ChatPictureImage(picture: picture, conversation: conversation)
        .frame(width: width, height: height)
        .clipShape(shape)
        .overlay(shape.strokeBorder(Palette.lineStrong, lineWidth: Size.hairline))
        .overlay { if looking { Glance(delay: Double(index) * 0.18).clipShape(shape) } }
        .contentShape(shape)
    }
    .buttonStyle(PressStyle())
    .flightMark(.chatPicture(picture.id))
    .landingHidden(.chatPicture(picture.id))
  }
}

extension RectangleCornerRadii {
  init(_ all: CGFloat) {
    self.init(topLeading: all, bottomLeading: all, bottomTrailing: all, topTrailing: all)
  }
}

/// A warm light crossing a picture Loci is looking at, again and again with a rest between.
private struct Glance: View {
  let delay: Double
  @Environment(\.reducesMotion) private var reduceMotion

  var body: some View {
    if !reduceMotion {
      TimelineView(.animation) { time in
        let cycle = 2.4
        let t = (time.date.timeIntervalSinceReferenceDate - delay).truncatingRemainder(dividingBy: cycle) / 1.5
        GeometryReader { space in
          LinearGradient(
            stops: [
              .init(color: .clear, location: 0), .init(color: Palette.accentGlint.opacity(0.55), location: 0.5),
              .init(color: .clear, location: 1),
            ], startPoint: .leading, endPoint: .trailing
          )
          .frame(width: space.size.width * 0.55)
          .rotationEffect(.degrees(14))
          .offset(x: (min(t, 1) * 1.9 - 0.6) * space.size.width)
          .opacity(t < 1 ? 1 : 0)
          .blendMode(.plusLighter)
        }
      }
      .allowsHitTesting(false)
    }
  }
}

/// A picture sent in a conversation, fetched from the host once and kept for the window.
struct ChatPictureImage: View {
  let picture: ChatPicture
  let conversation: ConversationRef
  var fit = ContentMode.fill
  @Environment(\.host) private var host
  @Environment(\.chatPictures) private var cache
  @State private var image: NSImage?

  var body: some View {
    ZStack {
      Palette.well
      if let shown = image ?? cache?.image(of: picture.id) {
        Image(nsImage: shown).resizable().aspectRatio(contentMode: fit)
      }
    }
    .task(id: picture.id) {
      guard cache?.image(of: picture.id) == nil else { return }
      if let cache {
        image = await cache.load(picture, in: conversation, from: host)
      } else if let data = try? await host.run(ReadChatPicture(in: conversation, named: picture.name)) {
        image = NSImage(data: data)
      }
    }
  }
}

/// The pictures sent in conversations that this window has shown, by the upload they came in.
@MainActor
final class ChatPictureCache {
  private let kept = NSCache<NSString, NSImage>()

  func image(of id: EntityID) -> NSImage? {
    kept.object(forKey: id.description as NSString)
  }

  /// Keeps a picture the window already has, such as one just sent from the tray.
  func keep(_ image: NSImage, as id: EntityID) {
    kept.setObject(image, forKey: id.description as NSString)
  }

  func load(_ picture: ChatPicture, in conversation: ConversationRef, from host: any LociModel.Host) async -> NSImage? {
    guard let data = try? await host.run(ReadChatPicture(in: conversation, named: picture.name)),
      let image = NSImage(data: data)
    else { return nil }
    keep(image, as: picture.id)
    return image
  }
}

extension EnvironmentValues {
  /// Set by the window, so a picture is fetched once however often it is shown.
  @Entry var chatPictures: ChatPictureCache?
}

extension View {
  /// Keeps this hidden while a picture is flying to `mark`, so the picture lands in its place.
  func landingHidden(_ mark: FlightMark) -> some View {
    modifier(LandingHidden(mark: mark))
  }
}

private struct LandingHidden: ViewModifier {
  @Environment(\.flights) private var flights
  let mark: FlightMark

  func body(content: Content) -> some View {
    content.opacity(flights?.isLanding(on: mark) == true ? 0 : 1)
  }
}
