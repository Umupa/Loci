import ImageIO
import LociModel
import SwiftUI

/// A picture from its bytes, downsampled to display pixels and cached in memory so scroll rows never
/// decode full-resolution images synchronously on the main thread.
enum Picture {
  static func image(_ data: Data) -> Image? {
    image(data, maxPixels: 512)
  }

  static func image(_ data: Data, maxPixels: Int) -> Image? {
    decodeCGImage(data, maxPixels: maxPixels).map { Image(decorative: $0, scale: 1) }
  }

  @concurrent
  static func thumbnail(_ data: Data, maxPixels: Int) async -> Image? {
    decodeCGImage(data, maxPixels: maxPixels).map { Image(decorative: $0, scale: 1) }
  }

  @concurrent
  static func thumbnailCGImage(_ data: Data, maxPixels: Int) async -> CGImage? {
    decodeCGImage(data, maxPixels: maxPixels)
  }

  @MainActor
  static func platformImage(from cgImage: CGImage) -> PlatformImage {
    #if canImport(UIKit)
      UIImage(cgImage: cgImage)
    #else
      NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
    #endif
  }

  private static func decodeCGImage(_ data: Data, maxPixels: Int) -> CGImage? {
    guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
    let options: [CFString: Any] = [
      kCGImageSourceCreateThumbnailFromImageAlways: true,
      kCGImageSourceThumbnailMaxPixelSize: maxPixels,
      kCGImageSourceCreateThumbnailWithTransform: true,
      kCGImageSourceShouldCacheImmediately: true,
    ]
    return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
      ?? CGImageSourceCreateImageAtIndex(source, 0, nil)
  }
}

/// Bounded in-memory cache of decoded item cover thumbnails for mobile lists and cards.
@MainActor
enum CoverThumbnailCache {
  private struct Key: Hashable {
    let item: EntityID
    let pixels: Int
  }

  private static var cache: [Key: Image] = [:]
  private static var order: [Key] = []
  private static let capacity = 160

  static func image(for item: EntityID, pixels: Int) -> Image? {
    cache[Key(item: item, pixels: pixels)]
  }

  static func store(_ image: Image, for item: EntityID, pixels: Int) {
    let key = Key(item: item, pixels: pixels)
    if cache[key] == nil { order.append(key) }
    cache[key] = image
    if order.count > capacity {
      let evicted = order.removeFirst()
      cache.removeValue(forKey: evicted)
    }
  }
}
