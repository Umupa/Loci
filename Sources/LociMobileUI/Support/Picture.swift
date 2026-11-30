import ImageIO
import SwiftUI

/// A picture from its bytes, as the host sends a cover or the companion's face; `nil` when they are not one.
enum Picture {
  static func image(_ data: Data) -> Image? {
    guard let source = CGImageSourceCreateWithData(data as CFData, nil),
      let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
    else { return nil }
    return Image(decorative: image, scale: 1)
  }
}
