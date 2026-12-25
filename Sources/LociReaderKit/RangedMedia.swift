import AVFoundation
import LociModel
import UniformTypeIdentifiers

/// Media downloaded on another Mac, played by asking its host for each range of bytes the player wants.
///
/// The player reads through a scheme of its own, so every request comes here instead of to the network. The
/// host is asked for whole chunks (`MediaChunks`), prefetched in a sliding parallel window with head+tail
/// container caching and answered on a dedicated serial background queue off the main thread.
public final class RangedMedia: NSObject, AVAssetResourceLoaderDelegate, Sendable {
  public static let scheme = "loci-media"
  /// Default chunk size for podcasts and audio (`IP-S50`: 512 KiB).
  public static let chunk = 512 * 1024

  private let info: MediaFileInfo
  private let chunkSize: Int
  private let url: URL
  private let chunks: MediaChunks
  private let loader: Loader

  /// The extension of the file on the other Mac, which says what is in it.
  public var fileExtension: String { info.fileExtension }

  /// Adaptive chunk size: 512 KiB for audio/podcasts and small files, scaling to 1–2 MiB for high-bitrate video
  /// so large video files sustain high throughput over high-RTT relays with fewer round-trips.
  public static func chunkSize(for info: MediaFileInfo) -> Int {
    if PlayerSource.isSound(info.fileExtension) || info.byteCount <= 16 * 1024 * 1024 {
      return chunk
    }
    if info.byteCount < 64 * 1024 * 1024 {
      return 1024 * 1024
    }
    return 2 * 1024 * 1024
  }

  public init?(item: EntityID, info: MediaFileInfo, host: any LociModel.Host) {
    var parts = URLComponents()
    parts.scheme = Self.scheme
    parts.host = "item"
    parts.path = "/\(item).\(info.fileExtension)"
    guard let url = parts.url else { return nil }
    let chosenChunkSize = Self.chunkSize(for: info)
    self.info = info
    self.chunkSize = chosenChunkSize
    self.url = url
    let chunks = MediaChunks(
      size: chosenChunkSize, byteCount: info.byteCount, fileExtension: info.fileExtension
    ) { offset, length throws(HostError) in
      try await host.run(ReadMediaBytes(item: item, offset: offset, length: length))
    }
    self.chunks = chunks
    self.loader = Loader(info: info, chunkSize: chosenChunkSize, chunks: chunks)
    Task { await chunks.prefetchInitial() }
  }

  /// An asset whose bytes all come through this object, which the asset keeps for as long as it plays.
  public func asset() -> AVURLAsset {
    let chunks = self.chunks
    Task { await chunks.prefetchInitial() }
    let asset = AVURLAsset(url: url)
    asset.resourceLoader.setDelegate(self, queue: loader.queue)
    return asset
  }

  /// The ranges to read for a whole download: from `start` to `end`, a chunk at a time.
  public static func chunks(from start: Int64, to end: Int64) -> [(offset: Int64, length: Int)] {
    stride(from: start, to: end, by: chunk).map { offset in (offset, Int(min(Int64(chunk), end - offset))) }
  }

  public func resourceLoader(
    _ resourceLoader: AVAssetResourceLoader,
    shouldWaitForLoadingOfRequestedResource loadingRequest: AVAssetResourceLoadingRequest
  ) -> Bool {
    loader.assumeIsolated { loader in loader.start(loadingRequest) }
    return true
  }

  public func resourceLoader(
    _ resourceLoader: AVAssetResourceLoader, didCancel loadingRequest: AVAssetResourceLoadingRequest
  ) {
    loader.assumeIsolated { loader in loader.cancel(loadingRequest) }
  }
}

/// Runs `AVAssetResourceLoader` request fulfillment on its own serial background queue.
private actor Loader {
  nonisolated let queue: DispatchSerialQueue
  private let info: MediaFileInfo
  private let chunkSize: Int
  private let chunks: MediaChunks
  private var reading: [ObjectIdentifier: Task<Void, Never>] = [:]

  nonisolated var unownedExecutor: UnownedSerialExecutor {
    queue.asUnownedSerialExecutor()
  }

  init(info: MediaFileInfo, chunkSize: Int, chunks: MediaChunks) {
    self.queue = DispatchSerialQueue(label: "loci.ranged-media", qos: .userInitiated)
    self.info = info
    self.chunkSize = chunkSize
    self.chunks = chunks
  }

  func start(_ request: AVAssetResourceLoadingRequest) {
    if let content = request.contentInformationRequest {
      content.contentType = UTType(filenameExtension: info.fileExtension)?.identifier
      content.contentLength = info.byteCount
      content.isByteRangeAccessSupported = true
    }
    guard let data = request.dataRequest else {
      request.finishLoading()
      return
    }
    let startOffset = data.currentOffset
    let end =
      data.requestsAllDataToEndOfResource
      ? info.byteCount : min(info.byteCount, data.requestedOffset + Int64(data.requestedLength))
    let isTinyContentProbe = request.contentInformationRequest != nil && (end - startOffset) <= 16
    let key = ObjectIdentifier(request)
    let size = Int64(chunkSize)
    let stepSize = chunkSize
    reading[key] = Task { [chunks] in
      defer { reading[key] = nil }
      var offset = startOffset
      guard let needed = MediaChunks.covering(from: offset, to: end, size: stepSize) else {
        return request.finishLoading()
      }
      for index in needed {
        let bytes: Data
        do throws(HostError) {
          bytes = try await chunks.streamChunk(
            index, requestedEnd: needed.upperBound, isProbe: isTinyContentProbe)
        } catch {
          await chunks.forget(index)
          if !Task.isCancelled { request.finishLoading(with: error) }
          return
        }
        guard !Task.isCancelled else { return }
        let base = Int64(index) * size
        let upper = min(end, base + Int64(bytes.count))
        guard offset < upper else { break }
        let lowerIndex = bytes.startIndex + Int(offset - base)
        let upperIndex = bytes.startIndex + Int(upper - base)
        data.respond(with: Data(bytes[lowerIndex..<upperIndex]))
        offset = upper
      }
      if !Task.isCancelled {
        request.finishLoading()
      }
    }
  }

  func cancel(_ request: AVAssetResourceLoadingRequest) {
    reading.removeValue(forKey: ObjectIdentifier(request))?.cancel()
  }
}
