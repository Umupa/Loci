import AppKit

/// A cover shrunk to a few pixels and drawn large again, so only its colors are left, a little darker; a
/// square cover can then sit whole in the middle of a wider frame with no letters showing around it.
enum CoverWash {
  private static let few = 6
  private static let side = 64
  static let byteBudget = side * side * 4

  static func of(_ image: NSImage) -> NSImage? {
    guard let picture = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
    return cgImage(of: picture).map { NSImage(cgImage: $0, size: NSSize(width: side, height: side)) }
  }

  nonisolated static func cgImage(of picture: CGImage) -> CGImage? {
    guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
      let tiny = CGContext(
        data: nil, width: few, height: few, bitsPerComponent: 8, bytesPerRow: few * 4, space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
      let wash = CGContext(
        data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4, space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { return nil }
    tiny.interpolationQuality = .high
    tiny.draw(picture, in: CGRect(x: 0, y: 0, width: few, height: few))
    guard let small = tiny.makeImage() else { return nil }
    let rect = CGRect(x: 0, y: 0, width: side, height: side)
    wash.interpolationQuality = .high
    wash.draw(small, in: rect)
    wash.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 0, alpha: darkening))
    wash.fill(rect)
    return wash.makeImage()
  }

  private static let darkening: CGFloat = 0.12
}
