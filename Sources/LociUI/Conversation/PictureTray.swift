import AppKit
import LociModel
import SwiftUI
import UniformTypeIdentifiers

/// The pictures waiting in a composer to go with the next message: pasted, dropped or chosen, in that order, at
/// most `ChatPicture.mostInAMessage`. A drag holding pictures over the conversation lights the composer.
@MainActor
@Observable
final class PictureTray {
  struct Picture: Identifiable, Equatable {
    let id = UUID()
    let source: Source
    let preview: NSImage

    enum Source: Equatable {
      /// A file on this Mac, sent as it is.
      case file(URL)
      /// Bytes with no file, such as a screenshot pasted from the clipboard, as PNG.
      case bytes(Data)
    }
  }

  private(set) var pictures: [Picture] = []
  /// Whether something holding pictures is being dragged over the conversation.
  var dragging = false
  /// Whether the pictures are on their way to the host; they stay in the tray until they have gone.
  var sending = false

  var isFull: Bool { pictures.count >= ChatPicture.mostInAMessage }

  func add(_ picture: Picture) {
    guard !isFull, !sending else { return }
    pictures.append(picture)
  }

  func remove(_ id: Picture.ID) {
    guard !sending else { return }
    pictures.removeAll { $0.id == id }
  }

  /// Empties the tray once the pictures have gone, or puts them back when they could not.
  func clear() {
    pictures = []
  }

  /// A picture file on this Mac; `nil` for one that is no picture.
  static func file(_ url: URL) -> Picture? {
    guard UTType(filenameExtension: url.pathExtension)?.conforms(to: .image) == true,
      let image = NSImage(contentsOf: url), image.isValid
    else { return nil }
    return Picture(source: .file(url), preview: image)
  }

  /// The pictures on `board`: picture files copied in Finder, else a picture itself, such as a screenshot.
  static func pasted(from board: NSPasteboard) -> [Picture] {
    let options: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingContentsConformToTypes: [UTType.image.identifier]]
    if let urls = board.readObjects(forClasses: [NSURL.self], options: options) as? [URL], !urls.isEmpty {
      return urls.compactMap(file)
    }
    guard board.availableType(from: [.png, .tiff]) != nil, let image = NSImage(pasteboard: board),
      let png = FeedbackImages.png(image)
    else { return [] }
    return [Picture(source: .bytes(png), preview: image)]
  }

  /// Reads the pictures among what was dropped, each handed over on the main actor as it is read; anything else
  /// is left to `others`.
  static func dropped(
    _ providers: [NSItemProvider], into add: @escaping @MainActor @Sendable (Picture) -> Void,
    others: ([NSItemProvider]) -> Void
  ) {
    var rest: [NSItemProvider] = []
    for provider in providers {
      if provider.hasItemConformingToTypeIdentifier(UTType.image.identifier),
        provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier)
      {
        _ = provider.loadTransferable(type: URL.self) { result in
          guard let url = try? result.get() else { return }
          Task { @MainActor in if let picture = file(url) { add(picture) } }
        }
      } else if !provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier),
        provider.canLoadObject(ofClass: NSImage.self)
      {
        _ = provider.loadObject(ofClass: NSImage.self) { image, _ in
          guard let image = image as? NSImage, let png = FeedbackImages.png(image) else { return }
          Task { @MainActor in add(Picture(source: .bytes(png), preview: NSImage(data: png) ?? image)) }
        }
      } else {
        rest.append(provider)
      }
    }
    if !rest.isEmpty { others(rest) }
  }

  /// Whether a drag holds pictures this tray takes.
  static func holdsPictures(_ info: DropInfo) -> Bool {
    info.hasItemsConforming(to: [.image])
  }
}

extension EnvironmentValues {
  /// The tray of the conversation shown here; without one, pictures cannot be sent.
  @Entry var pictureTray: PictureTray?
}
