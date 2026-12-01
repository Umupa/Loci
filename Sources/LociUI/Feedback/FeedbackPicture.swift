import AppKit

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
    context.setStrokeColor(Tones.accent.usingColorSpace(.sRGB)?.cgColor ?? Tones.accent.cgColor)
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
