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
  private var order: [URL] = []
  private var asked: Set<URL> = []
  private static let capacity = 128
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
      let image = await Self.decode(data)
    else {
      asked.remove(url)
      return
    }
    images[url] = image
    order.append(url)
    if order.count > Self.capacity {
      let evicted = order.removeFirst()
      images.removeValue(forKey: evicted)
      washes.removeValue(forKey: evicted)
      asked.remove(evicted)
    }
  }

  @concurrent
  private static func decode(_ data: Data) async -> NSImage? {
    guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
    let options: [CFString: Any] = [
      kCGImageSourceCreateThumbnailFromImageAlways: true,
      kCGImageSourceThumbnailMaxPixelSize: maxPixels,
      kCGImageSourceCreateThumbnailWithTransform: true,
      kCGImageSourceShouldCacheImmediately: true,
    ]
    guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
      return NSImage(data: data)
    }
    return NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
  }
}

extension EnvironmentValues {
  /// Set by the window; without it, pictures on the web leave their places blank.
  @Entry var webPictures: WebPictures?
}
