import ImageIO
import LociModel
import SwiftUI

/// A picture from its bytes, downsampled to display pixels and force-decoded off the main actor into a
/// memory-bounded `NSCache` so scrolling 1,000 items or switching shelves hits RAM in microseconds.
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
    guard
      let source = CGImageSourceCreateWithData(
        data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary)
    else { return nil }
    let options: [CFString: Any] = [
      kCGImageSourceCreateThumbnailFromImageAlways: true,
      kCGImageSourceThumbnailMaxPixelSize: maxPixels,
      kCGImageSourceCreateThumbnailWithTransform: true,
      kCGImageSourceShouldCacheImmediately: true,
    ]
    return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
      ?? CGImageSourceCreateImageAtIndex(
        source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
  }
}

/// Memory-bounded `NSCache` of force-decoded item cover thumbnails keyed by `(itemID, contentHash, sizeBucket)`.
@MainActor
enum CoverThumbnailCache {
  nonisolated static let buckets = [160, 320, 640, 1280]

  nonisolated static func bucket(for pixels: Int) -> Int {
    guard pixels > 0 else { return buckets[0] }
    for candidate in buckets where pixels <= candidate { return candidate }
    return buckets[buckets.count - 1]
  }

  @MainActor
  final class Entry {
    let cgImage: CGImage
    let platformImage: PlatformImage
    let image: Image
    let bytes: Int

    init(cgImage: CGImage) {
      self.cgImage = cgImage
      self.platformImage = Picture.platformImage(from: cgImage)
      self.image = Image(decorative: cgImage, scale: 1)
      self.bytes = cgImage.bytesPerRow * cgImage.height
    }
  }

  private struct RequestKey: Hashable {
    let item: EntityID
    let contentHash: ContentHash?
    let bucket: Int

    var cacheKey: NSString { "\(item.description)|\(contentHash?.description ?? "")|\(bucket)" as NSString }
  }

  private struct GroupKey: Hashable {
    let item: EntityID
    let contentHash: ContentHash?
  }

  private static let storage: NSCache<NSString, Entry> = {
    let cache = NSCache<NSString, Entry>()
    cache.countLimit = 320
    cache.totalCostLimit = 48 * 1024 * 1024
    return cache
  }()
  private static var knownBuckets: [GroupKey: Set<Int>] = [:]
  private static var absent: Set<GroupKey> = []
  private static var pending: [RequestKey: Task<Entry?, Never>] = [:]

  static func entry(for item: EntityID, contentHash: ContentHash? = nil, pixels: Int) -> Entry? {
    let target = bucket(for: pixels)
    let exact = RequestKey(item: item, contentHash: contentHash, bucket: target)
    if let hit = storage.object(forKey: exact.cacheKey) { return hit }
    let group = GroupKey(item: item, contentHash: contentHash)
    if let buckets = knownBuckets[group] {
      for candidate in buckets.sorted() where candidate >= target {
        let higher = RequestKey(item: item, contentHash: contentHash, bucket: candidate)
        if let hit = storage.object(forKey: higher.cacheKey) { return hit }
      }
    }
    if contentHash == nil {
      return fallbackAcrossStamps(for: item, minBucket: target)
    }
    return nil
  }

  static func image(for item: EntityID, contentHash: ContentHash? = nil, pixels: Int) -> Image? {
    entry(for: item, contentHash: contentHash, pixels: pixels)?.image
  }

  static func bestImage(for item: EntityID, contentHash: ContentHash? = nil) -> Image? {
    if let contentHash {
      let group = GroupKey(item: item, contentHash: contentHash)
      if let buckets = knownBuckets[group] {
        for candidate in buckets.sorted(by: >) {
          let key = RequestKey(item: item, contentHash: contentHash, bucket: candidate)
          if let hit = storage.object(forKey: key.cacheKey) { return hit.image }
        }
      }
    }
    return fallbackAcrossStamps(for: item, minBucket: 0)?.image
  }

  private static func fallbackAcrossStamps(for item: EntityID, minBucket: Int) -> Entry? {
    var bestBucket = -1
    var best: Entry?
    for (group, buckets) in knownBuckets where group.item == item {
      for candidate in buckets where candidate >= minBucket && candidate > bestBucket {
        let key = RequestKey(item: item, contentHash: group.contentHash, bucket: candidate)
        if let hit = storage.object(forKey: key.cacheKey) {
          bestBucket = candidate
          best = hit
        }
      }
    }
    return best
  }

  static func store(_ cgImage: CGImage, for item: EntityID, contentHash: ContentHash? = nil, pixels: Int) -> Entry {
    let target = bucket(for: pixels)
    let group = GroupKey(item: item, contentHash: contentHash)
    let key = RequestKey(item: item, contentHash: contentHash, bucket: target)
    let built = Entry(cgImage: cgImage)
    storage.setObject(built, forKey: key.cacheKey, cost: built.bytes)
    knownBuckets[group, default: []].insert(target)
    absent.remove(group)
    return built
  }

  static func load(
    for item: Item, pixels: Int, from host: any LociModel.Host
  ) async -> Entry? {
    await load(for: item.id, contentHash: item.contentHash, pixels: pixels, from: host)
  }

  static func load(
    for itemID: EntityID, contentHash: ContentHash? = nil, pixels: Int, from host: any LociModel.Host
  ) async -> Entry? {
    let target = bucket(for: pixels)
    if let hit = entry(for: itemID, contentHash: contentHash, pixels: target) { return hit }
    let group = GroupKey(item: itemID, contentHash: contentHash)
    if absent.contains(group) { return nil }
    let key = RequestKey(item: itemID, contentHash: contentHash, bucket: target)
    if let task = pending[key] { return await task.value }
    let task = Task { () -> Entry? in
      defer { if !Task.isCancelled { pending[key] = nil } }
      let fetched: Data?
      do {
        fetched = try await host.run(ReadCover(item: itemID))
      } catch {
        return nil
      }
      guard let data = fetched else {
        if !Task.isCancelled { absent.insert(group) }
        return nil
      }
      guard let cgImage = await Picture.thumbnailCGImage(data, maxPixels: target), !Task.isCancelled else {
        return nil
      }
      return store(cgImage, for: itemID, contentHash: contentHash, pixels: target)
    }
    pending[key] = task
    return await task.value
  }
}
