import AppKit
import ImageIO
import LociModel
import SwiftUI

/// Pictures on the web that a panel or a follow shows, read through the host by their address and kept for the
/// window, downsampled off the main thread and bounded in memory.
@MainActor
@Observable
final class WebPictures {
  private var images: [URL: NSImage] = [:]
  private var washes: [URL: NSImage] = [:]
  private var sizes: [URL: Int] = [:]
  private var order: [URL] = []
  private var asked: Set<URL> = []
  private var totalBytes = 0
  private static let capacity = 128
  private static let byteLimit = 32 * 1024 * 1024
  private nonisolated static let maxPixels = 1024

  func image(of url: URL) -> NSImage? { images[url] }

  func wash(of url: URL) -> NSImage? {
    if let cached = washes[url] { return cached }
    guard let image = images[url], let computed = CoverWash.of(image) else { return nil }
    washes[url] = computed
    return computed
  }

  func load(_ url: URL, from host: any LociModel.Host) async {
    guard asked.insert(url).inserted else { return }
    guard let data = try? await host.run(ReadWebPicture(url: url)) ?? nil,
      let decoded = await Self.decode(data)
    else {
      asked.remove(url)
      return
    }
    images[url] = decoded.image
    sizes[url] = decoded.bytes
    totalBytes += decoded.bytes
    order.append(url)
    while order.count > Self.capacity || totalBytes > Self.byteLimit, order.count > 1 {
      let evicted = order.removeFirst()
      images.removeValue(forKey: evicted)
      washes.removeValue(forKey: evicted)
      if let removed = sizes.removeValue(forKey: evicted) { totalBytes -= removed }
      asked.remove(evicted)
    }
  }

  @concurrent
  private static func decode(_ data: Data) async -> (image: NSImage, bytes: Int)? {
    guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
    let options: [CFString: Any] = [
      kCGImageSourceCreateThumbnailFromImageAlways: true,
      kCGImageSourceThumbnailMaxPixelSize: maxPixels,
      kCGImageSourceCreateThumbnailWithTransform: true,
      kCGImageSourceShouldCacheImmediately: true,
    ]
    guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
      guard let fallback = NSImage(data: data) else { return nil }
      let estimate = max(Int(fallback.size.width * fallback.size.height) * 4, data.count)
      return (fallback, estimate)
    }
    let image = NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
    return (image, cgImage.bytesPerRow * cgImage.height)
  }
}

extension EnvironmentValues {
  /// Set by the window; without it, pictures on the web leave their places blank.
  @Entry var webPictures: WebPictures?
}
