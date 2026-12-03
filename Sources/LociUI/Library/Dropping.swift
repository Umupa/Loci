import AppKit
import LociModel
import SwiftUI
import UniformTypeIdentifiers

/// What a drag from Finder, a browser or another app brings that Loci can add.
enum Dropped: Equatable, Sendable {
  case link(URL)
  case textFile(TextFile)
  /// A video or audio file on this Mac.
  case mediaFile(URL)
  /// An EPUB or plain-text file on this Mac, taken in as a book.
  case bookFile(URL)

  /// The kinds of drag a page accepts: a file, a link, or text that is a link.
  static let types: [UTType] = [.fileURL, .url, .plainText]

  /// Starts reading each dragged thing during the drop, while it can still be read: a video, audio, EPUB or
  /// `.txt` file as itself, another file as a text file, a link as itself, text when it holds one link. Anything
  /// else comes to nothing.
  static func reading(_ providers: [NSItemProvider]) -> [AsyncStream<Dropped>] {
    providers.map(reading)
  }

  /// What was read, in the order it was dragged.
  static func collect(_ reading: [AsyncStream<Dropped>]) async -> [Dropped] {
    var dropped: [Dropped] = []
    for stream in reading {
      for await one in stream { dropped.append(one) }
    }
    return dropped
  }

  private static func reading(_ provider: NSItemProvider) -> AsyncStream<Dropped> {
    let (stream, continuation) = AsyncStream.makeStream(of: Dropped.self)
    func load<Value: Transferable>(_ type: Value.Type, as made: @escaping @Sendable (Value) -> Dropped?) {
      _ = provider.loadTransferable(type: type) { result in
        if let value = try? result.get(), let dropped = made(value) { continuation.yield(dropped) }
        continuation.finish()
      }
    }
    if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
      load(URL.self) { file in
        guard file.isFileURL else { return nil }
        if isMedia(file) { return .mediaFile(file) }
        if isBook(file) { return .bookFile(file) }
        return (try? TextFile(reading: file)).map(Dropped.textFile)
      }
    } else if provider.hasItemConformingToTypeIdentifier(UTType.url.identifier) {
      load(URL.self) { url in url.isWebLink ? .link(url) : nil }
    } else if provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier) {
      load(String.self) { text in link(in: text).map(Dropped.link) }
    } else {
      continuation.finish()
    }
    return stream
  }

  static func isMedia(_ file: URL) -> Bool {
    UTType(filenameExtension: file.pathExtension)?.conforms(to: .audiovisualContent) == true
  }

  /// EPUBs and plain `.txt` files are books; Markdown and other text files are articles.
  static func isBook(_ file: URL) -> Bool {
    ["epub", "txt"].contains(file.pathExtension.lowercased())
  }

  /// Text that is a link, or holds exactly one among other words.
  static func link(in text: String) -> URL? {
    if let url = URL(webLinkText: text) { return url }
    guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return nil }
    let links = detector.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap(\.url)
      .filter(\.isWebLink)
    return links.count == 1 ? links[0] : nil
  }
}

extension View {
  /// A text, video, audio or book file or a link dropped anywhere on the view is taken in, staying on the page. While
  /// something is dragged over it the view is outlined in amber. Pictures go to the conversation's tray instead,
  /// when there is one, and light its composer.
  func acceptingDrops() -> some View {
    modifier(AcceptingDrops(library: true))
  }

  /// Pictures dropped anywhere on the view go to the conversation's tray. Only a drag holding pictures is taken;
  /// whatever else comes with them goes into the library.
  func acceptingPictures() -> some View {
    modifier(AcceptingDrops(library: false))
  }
}

private struct AcceptingDrops: ViewModifier {
  let library: Bool
  @Environment(\.takeIn) private var takeIn
  @Environment(\.pictureTray) private var tray
  @State private var targeted = false

  func body(content: Content) -> some View {
    content
      .overlay {
        if targeted {
          RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
            .fill(Palette.accent.opacity(0.06))
            .strokeBorder(Palette.accent, lineWidth: 2)
            .padding(Spacing.xs)
            .allowsHitTesting(false)
        }
      }
      .onDrop(of: types, delegate: Delivery(library: takeIn, takesAll: library, tray: tray, targeted: $targeted))
  }

  private var types: [UTType] {
    (library && takeIn != nil ? Dropped.types : []) + (tray != nil ? [.image] : [])
  }
}

/// Hands what was dropped to the tray or the library, and says which one it is headed for while it hovers.
private struct Delivery: DropDelegate {
  let library: TakeIn?
  /// Whether anything the library takes is taken, not only a drag holding pictures.
  let takesAll: Bool
  let tray: PictureTray?
  @Binding var targeted: Bool

  func validateDrop(info: DropInfo) -> Bool {
    (tray != nil && PictureTray.holdsPictures(info)) || (takesAll && library != nil)
  }

  func dropEntered(info: DropInfo) {
    if let tray, PictureTray.holdsPictures(info), !tray.isFull {
      withAnimation(Motion.quick) { tray.dragging = true }
    } else if takesAll, library != nil {
      targeted = true
    }
  }

  func dropExited(info: DropInfo) {
    withAnimation(Motion.quick) { tray?.dragging = false }
    targeted = false
  }

  func performDrop(info: DropInfo) -> Bool {
    dropExited(info: info)
    let providers = info.itemProviders(for: [.fileURL, .url, .plainText, .image])
    let library = library
    let toLibrary: ([NSItemProvider]) -> Void = { rest in
      guard let library else { return }
      let reading = Dropped.reading(rest)
      Task { @MainActor in library.dropped(await Dropped.collect(reading)) }
    }
    guard let tray else {
      toLibrary(providers)
      return true
    }
    PictureTray.dropped(
      providers, into: { picture in withAnimation(Motion.arrive) { tray.add(picture) } }, others: toLibrary)
    return true
  }
}
