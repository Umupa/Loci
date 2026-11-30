import ImageIO
import SwiftUI

/// The companion's picture in a circle, or its initial when the glance has none.
public struct CompanionAvatar: View {
  let picture: Data?
  let name: String
  let size: CGFloat

  public init(picture: Data?, name: String, size: CGFloat) {
    self.picture = picture
    self.name = name
    self.size = size
  }

  public var body: some View {
    Group {
      if let image = picture.flatMap(Self.image) {
        Image(decorative: image, scale: 1).resizable().scaledToFill()
      } else {
        Text(name.prefix(1).uppercased())
          .font(.system(size: size * 0.46, weight: .semibold))
          .foregroundStyle(GlanceInk.onAccent)
          .frame(maxWidth: .infinity, maxHeight: .infinity)
          .background(GlanceInk.accent)
      }
    }
    .frame(width: size, height: size)
    .clipShape(.circle)
  }

  nonisolated static func image(_ data: Data) -> CGImage? {
    CGImageSourceCreateWithData(data as CFData, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) }
  }
}

extension Glance {
  /// The companion's picture shrunk to `side` pixels as PNG, small enough to keep in a glance; `nil` when it cannot
  /// be read.
  public static func thumbnail(of picture: Data, side: Int = 120) -> Data? {
    guard let source = CGImageSourceCreateWithData(picture as CFData, nil),
      let image = CGImageSourceCreateThumbnailAtIndex(
        source, 0,
        [
          kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: side,
          kCGImageSourceCreateThumbnailWithTransform: true,
        ] as CFDictionary)
    else { return nil }
    let data = NSMutableData()
    guard let destination = CGImageDestinationCreateWithData(data, "public.png" as CFString, 1, nil) else { return nil }
    CGImageDestinationAddImage(destination, image, nil)
    return CGImageDestinationFinalize(destination) ? data as Data : nil
  }
}
