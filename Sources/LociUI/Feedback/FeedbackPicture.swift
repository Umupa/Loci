import AppKit
import UniformTypeIdentifiers

/// The picture sent with feedback: the window as it was, with the boxes drawn on it.
enum FeedbackPicture {
  /// `boxes` are fractions of the picture, from its top left. `line` is the boxes' width in the picture's pixels.
  static func png(of picture: CGImage, boxes: [CGRect], line: CGFloat) -> Data? {
    let width = CGFloat(picture.width)
    let height = CGFloat(picture.height)
    guard let space = CGColorSpace(name: CGColorSpace.sRGB),
      let context = CGContext(
        data: nil, width: picture.width, height: picture.height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { return nil }
    context.draw(picture, in: CGRect(x: 0, y: 0, width: width, height: height))
    context.setStrokeColor(Tones.Marked.fill.usingColorSpace(.sRGB)?.cgColor ?? Tones.Marked.fill.cgColor)
    context.setLineWidth(line)
    for box in boxes {
      let frame = CGRect(
        x: box.minX * width, y: (1 - box.maxY) * height, width: box.width * width, height: box.height * height
      )
      .insetBy(dx: line / 2, dy: line / 2)
      context.addPath(CGPath(roundedRect: frame, cornerWidth: line, cornerHeight: line, transform: nil))
      context.strokePath()
    }
    guard let drawn = context.makeImage() else { return nil }
    return NSBitmapImageRep(cgImage: drawn).representation(using: .png, properties: [:])
  }
}

/// Images given to the feedback card from elsewhere: pasted from another app's screenshot, dropped from Finder or a
/// browser, or chosen from disk.
enum FeedbackImages {
  static let droppable: [UTType] = [.fileURL, .image]

  /// The image on `board`, as a PNG: an image itself, or an image file copied in Finder; `nil` for anything else,
  /// such as text, which is pasted as usual.
  @MainActor static func pasted(from board: NSPasteboard) -> Data? {
    if let urls = board.readObjects(
      forClasses: [NSURL.self], options: [.urlReadingContentsConformToTypes: [UTType.image.identifier]]) as? [URL],
      let image = urls.first.flatMap(NSImage.init(contentsOf:))
    {
      return png(image)
    }
    guard board.availableType(from: [.png, .tiff]) != nil, let image = NSImage(pasteboard: board) else { return nil }
    return png(image)
  }

  /// Reads what was dropped and hands each image over as a PNG, on the main actor.
  static func load(_ providers: [NSItemProvider], into add: @escaping @MainActor @Sendable (Data) -> Void) {
    for provider in providers {
      if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
        _ = provider.loadObject(ofClass: URL.self) { url, _ in
          guard let data = url.flatMap(NSImage.init(contentsOf:)).flatMap(png) else { return }
          Task { @MainActor in add(data) }
        }
      } else if provider.canLoadObject(ofClass: NSImage.self) {
        _ = provider.loadObject(ofClass: NSImage.self) { image, _ in
          guard let data = (image as? NSImage).flatMap(png) else { return }
          Task { @MainActor in add(data) }
        }
      }
    }
  }

  static func png(_ image: NSImage) -> Data? {
    guard let tiff = image.tiffRepresentation, let bitmap = NSBitmapImageRep(data: tiff) else { return nil }
    return bitmap.representation(using: .png, properties: [:])
  }
}
