import AppKit

/// A picture standing on its own line in the reading text: holds a pre-rendered rounded bitmap without
/// retaining the original full-resolution image, and adapts its bounds to the current column width.
final class ReaderFigureAttachment: NSTextAttachment {
  let source: String
  let naturalSize: CGSize

  @MainActor init(image: NSImage, source: String) {
    self.source = source
    self.naturalSize = image.size
    super.init(data: nil, ofType: nil)
    self.image = Self.roundedBitmap(from: image)
  }

  required init?(coder: NSCoder) { nil }

  override func attachmentBounds(
    for attributes: [NSAttributedString.Key: Any], location: any NSTextLocation, textContainer: NSTextContainer?,
    proposedLineFragment: CGRect, position: CGPoint
  ) -> CGRect {
    guard naturalSize.width > 0 else { return .zero }
    let available = max(1, proposedLineFragment.width)
    let width = min(naturalSize.width, available)
    return CGRect(x: 0, y: 0, width: width, height: naturalSize.height * width / naturalSize.width)
  }

  @MainActor private static func roundedBitmap(from image: NSImage) -> NSImage {
    let size = image.size
    guard size.width > 0, size.height > 0 else { return image }
    let scale = max(1, min(2, Int((NSScreen.main?.backingScaleFactor ?? 2).rounded())))
    let pixelWidth = max(1, Int((size.width * CGFloat(scale)).rounded()))
    let pixelHeight = max(1, Int((size.height * CGFloat(scale)).rounded()))
    guard
      let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: pixelWidth, pixelsHigh: pixelHeight, bitsPerSample: 8,
        samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0,
        bitsPerPixel: 0)
    else { return image }
    rep.size = size
    NSGraphicsContext.saveGraphicsState()
    if let context = NSGraphicsContext(bitmapImageRep: rep) {
      NSGraphicsContext.current = context
      let rect = CGRect(origin: .zero, size: size)
      NSBezierPath(roundedRect: rect, xRadius: Radius.group, yRadius: Radius.group).addClip()
      image.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1)
    }
    NSGraphicsContext.restoreGraphicsState()
    let result = NSImage(size: size)
    result.addRepresentation(rep)
    return result
  }
}
