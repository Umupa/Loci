import AppKit
import ImageIO
import LociModel
import SwiftUI
import UniformTypeIdentifiers

/// Decoded covers for the window, downsampled and pre-decoded off the main actor into coarse Retina size buckets
/// and stored in a memory-bounded `NSCache` so category switches, window resizes, and 120fps scrolls hit RAM in
/// microseconds without main-thread JPEG decoding.
@MainActor
@Observable
final class Covers {
  nonisolated static let buckets = [80, 112, 128, 256, 512, 1024, 2048]

  nonisolated static func bucket(for pixels: Int) -> Int {
    guard pixels > 0 else { return 0 }
    for candidate in buckets where pixels <= candidate { return candidate }
    return buckets[buckets.count - 1]
  }

  private struct Request: Hashable {
    let item: EntityID
    let contentHash: ContentHash?
    let bucket: Int

    var cacheKey: NSString { "\(item.description)|\(contentHash?.description ?? "")|\(bucket)" as NSString }
  }

  private struct AbsentKey: Hashable {
    let item: EntityID
    let contentHash: ContentHash?
  }

  @ObservationIgnored private let storage = NSCache<NSString, CoverPicture>()
  @ObservationIgnored private var knownBuckets: [AbsentKey: Set<Int>] = [:]
  @ObservationIgnored private var absent: Set<AbsentKey> = []
  @ObservationIgnored private var pending: [Request: Task<CoverPicture?, Never>] = [:]
  private(set) var revision = 0

  init(countLimit: Int = 320, byteLimit: Int = 96 * 1024 * 1024) {
    storage.countLimit = countLimit
    storage.totalCostLimit = byteLimit
  }

  func image(of item: EntityID, contentHash: ContentHash? = nil) -> NSImage? {
    bestPicture(for: item, contentHash: contentHash)?.image
  }

  /// A decoded cover already in memory for `item` at or above `pixels`, or `nil` when a sharper decode is needed.
  func cachedPicture(for item: EntityID, contentHash: ContentHash? = nil, pixels: Int) -> CoverPicture? {
    let target = Self.bucket(for: pixels)
    guard target > 0 else { return nil }
    let exact = Request(item: item, contentHash: contentHash, bucket: target)
    if let hit = storage.object(forKey: exact.cacheKey) { return hit }
    let group = AbsentKey(item: item, contentHash: contentHash)
    if let buckets = knownBuckets[group] {
      for candidate in buckets.sorted() where candidate >= target {
        let higher = Request(item: item, contentHash: contentHash, bucket: candidate)
        if let hit = storage.object(forKey: higher.cacheKey) { return hit }
      }
    }
    if contentHash == nil, let anyStampHit = fallbackAcrossStamps(for: item, minBucket: target) {
      return anyStampHit
    }
    return nil
  }

  /// The sharpest decoded cover currently in memory for `item`, even if smaller than the target bucket, so views
  /// never flash a paper placeholder while a higher resolution bucket decodes.
  func bestPicture(for item: EntityID, contentHash: ContentHash? = nil) -> CoverPicture? {
    if let contentHash {
      let group = AbsentKey(item: item, contentHash: contentHash)
      if let buckets = knownBuckets[group] {
        for candidate in buckets.sorted(by: >) {
          let key = Request(item: item, contentHash: contentHash, bucket: candidate)
          if let hit = storage.object(forKey: key.cacheKey) { return hit }
        }
      }
    }
    return fallbackAcrossStamps(for: item, minBucket: 0)
  }

  private func fallbackAcrossStamps(for item: EntityID, minBucket: Int) -> CoverPicture? {
    var bestBucket = -1
    var best: CoverPicture?
    for (group, buckets) in knownBuckets where group.item == item {
      for candidate in buckets where candidate >= minBucket && candidate > bestBucket {
        let key = Request(item: item, contentHash: group.contentHash, bucket: candidate)
        if let hit = storage.object(forKey: key.cacheKey) {
          bestBucket = candidate
          best = hit
        }
      }
    }
    return best
  }

  /// The host has a new user-selected cover, so mounted views fetch it at their display size.
  func invalidate(_ item: EntityID) {
    let groups = knownBuckets.keys.filter { $0.item == item }
    for group in groups {
      if let buckets = knownBuckets.removeValue(forKey: group) {
        for bucket in buckets {
          storage.removeObject(forKey: Request(item: item, contentHash: group.contentHash, bucket: bucket).cacheKey)
        }
      }
    }
    absent = absent.filter { $0.item != item }
    for key in pending.keys.filter({ $0.item == item }) {
      pending.removeValue(forKey: key)?.cancel()
    }
    revision += 1
  }

  /// Returns an existing picture at this size, reading it once from the host, and optionally keeping a live
  /// subscription while a busy item's cover is still being fetched.
  func load(_ item: Item, pixels: Int, watch: Bool = false, from host: any LociModel.Host) async -> CoverPicture? {
    await load(item.id, contentHash: item.contentHash, pixels: pixels, watch: watch, from: host)
  }

  /// Returns an existing picture for `itemID` at `pixels`, subscribing to `ItemCover` only when `watch` is true.
  func load(
    _ itemID: EntityID, contentHash: ContentHash? = nil, pixels: Int, watch: Bool = false,
    from host: any LociModel.Host
  ) async -> CoverPicture? {
    let bucket = Self.bucket(for: pixels)
    guard bucket > 0 else { return nil }
    if let hit = cachedPicture(for: itemID, contentHash: contentHash, pixels: bucket) {
      return hit
    }
    let group = AbsentKey(item: itemID, contentHash: contentHash)
    let key = Request(item: itemID, contentHash: contentHash, bucket: bucket)
    let startedAt = revision
    if !absent.contains(group), let picture = await read(key, group: group, from: host) {
      return picture
    }

    guard watch, !Task.isCancelled, revision == startedAt else { return nil }
    for await feed in host.subscribe(ItemCover(item: itemID)) {
      guard !Task.isCancelled, revision == startedAt else { return nil }
      if let picture = cachedPicture(for: itemID, contentHash: contentHash, pixels: bucket) {
        return picture
      }
      if case .value(let data?) = feed, let decoded = await Self.decode(data, pixels: bucket) {
        guard !Task.isCancelled, revision == startedAt else { return nil }
        let picture = CoverPicture(decoded.picture, wash: decoded.wash)
        absent.remove(group)
        remember(picture, for: key, group: group)
        return picture
      }
    }
    return nil
  }

  private func read(_ key: Request, group: AbsentKey, from host: any LociModel.Host) async -> CoverPicture? {
    if let task = pending[key] { return await task.value }
    let task = Task { () -> CoverPicture? in
      defer { if !Task.isCancelled { pending[key] = nil } }
      do {
        let data = try await host.run(ReadCover(item: key.item))
        guard let data else {
          if !Task.isCancelled { absent.insert(group) }
          return nil
        }
        guard let decoded = await Self.decode(data, pixels: key.bucket), !Task.isCancelled else { return nil }
        let picture = CoverPicture(decoded.picture, wash: decoded.wash)
        absent.remove(group)
        remember(picture, for: key, group: group)
        return picture
      } catch {
        return nil
      }
    }
    pending[key] = task
    return await task.value
  }

  static func decodePicture(_ data: Data, pixels: Int) async -> CoverPicture? {
    let target = max(bucket(for: pixels), 128)
    guard let decoded = await decode(data, pixels: target) else { return nil }
    return CoverPicture(decoded.picture, wash: decoded.wash)
  }

  @concurrent nonisolated private static func decode(
    _ data: Data, pixels: Int
  ) async -> (picture: CGImage, wash: CGImage?)? {
    guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary)
    else { return nil }
    guard
      let thumbnail = CGImageSourceCreateThumbnailAtIndex(
        source, 0,
        [
          kCGImageSourceCreateThumbnailFromImageAlways: true,
          kCGImageSourceCreateThumbnailWithTransform: true,
          kCGImageSourceShouldCacheImmediately: true,
          kCGImageSourceThumbnailMaxPixelSize: pixels,
        ] as CFDictionary)
    else { return nil }
    let wash = pixels > 80 ? CoverWash.cgImage(of: thumbnail) : nil
    return (thumbnail, wash)
  }

  private func remember(_ picture: CoverPicture, for key: Request, group: AbsentKey) {
    storage.setObject(picture, forKey: key.cacheKey, cost: picture.bytes)
    knownBuckets[group, default: []].insert(key.bucket)
  }
}

@MainActor
final class CoverPicture {
  let image: NSImage
  let wash: NSImage?
  let bytes: Int

  init(_ picture: CGImage, wash washCG: CGImage? = nil) {
    image = NSImage(cgImage: picture, size: .zero)
    let resolvedWash = washCG
    wash = resolvedWash.map { NSImage(cgImage: $0, size: NSSize(width: $0.width, height: $0.height)) }
    bytes = picture.bytesPerRow * picture.height + (resolvedWash.map { $0.bytesPerRow * $0.height } ?? 0)
  }
}

extension EnvironmentValues {
  @Entry var covers: Covers?
  /// Tests put their own in its place.
  @Entry var choosePicture = ChoosePicture.panel
}

/// Asks the person for a picture in a format Loci keeps; `nil` when they cancel.
struct ChoosePicture {
  let action: @MainActor () async -> URL?

  @MainActor func callAsFunction() async -> URL? {
    await action()
  }

  /// The system's open panel.
  static let panel = ChoosePicture {
    let panel = NSOpenPanel()
    panel.allowedContentTypes = Set(SetCover.formats.compactMap { UTType(filenameExtension: $0) })
      .sorted { $0.identifier < $1.identifier }
    panel.allowsMultipleSelection = false
    let response: NSApplication.ModalResponse
    if let window = NSApp.keyWindow ?? NSApp.mainWindow {
      response = await panel.beginSheetModal(for: window)
    } else {
      response = await panel.begin()
    }
    return response == .OK ? panel.url : nil
  }
}
