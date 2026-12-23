import AVFoundation
import LociModel
import UniformTypeIdentifiers

/// Media downloaded on another Mac, played by asking its host for each range of bytes the player wants.
///
/// The player reads through a scheme of its own, so every request comes here instead of to the network. The
/// host is asked for whole chunks (`MediaChunks`), and each request is answered from them on a dedicated serial
/// background queue so 512 KB chunk slicing and responses never run on the main thread.
public final class RangedMedia: NSObject, AVAssetResourceLoaderDelegate, Sendable {
  public static let scheme = "loci-media"
  /// How much one command asks for, so a long read can be given up part way and the player can start early.
  public static let chunk = 512 * 1024

  private let info: MediaFileInfo
  private let url: URL
  private let chunks: MediaChunks
  private let loader: Loader

  /// The extension of the file on the other Mac, which says what is in it.
  public var fileExtension: String { info.fileExtension }

  public init?(item: EntityID, info: MediaFileInfo, host: any LociModel.Host) {
    var parts = URLComponents()
    parts.scheme = Self.scheme
    parts.host = "item"
    parts.path = "/\(item).\(info.fileExtension)"
    guard let url = parts.url else { return nil }
    self.info = info
    self.url = url
    let chunks = MediaChunks(size: Self.chunk, byteCount: info.byteCount) { offset, length throws(HostError) in
      try await host.run(ReadMediaBytes(item: item, offset: offset, length: length))
    }
    self.chunks = chunks
    self.loader = Loader(info: info, chunks: chunks)
  }

  /// An asset whose bytes all come through this object, which the asset keeps for as long as it plays. The
  /// first chunks start reading at once, before the player asks for its first bytes and then for the rest.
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
  private let chunks: MediaChunks
  private var reading: [ObjectIdentifier: Task<Void, Never>] = [:]

  nonisolated var unownedExecutor: UnownedSerialExecutor {
    queue.asUnownedSerialExecutor()
  }

  init(info: MediaFileInfo, chunks: MediaChunks) {
    self.queue = DispatchSerialQueue(label: "loci.ranged-media", qos: .userInitiated)
    self.info = info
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
    let end =
      data.requestsAllDataToEndOfResource
      ? info.byteCount : min(info.byteCount, data.requestedOffset + Int64(data.requestedLength))
    let key = ObjectIdentifier(request)
    let size = Int64(RangedMedia.chunk)
    reading[key] = Task { [chunks] in
      defer { reading[key] = nil }
      var offset = data.currentOffset
      guard let needed = MediaChunks.covering(from: offset, to: end, size: RangedMedia.chunk) else {
        return request.finishLoading()
      }
      for index in needed {
        let bytes: Data
        do throws(HostError) {
          bytes = try await chunks.chunk(index, readingAheadTo: needed.upperBound)
        } catch {
          await chunks.forget(index)
          if !Task.isCancelled { request.finishLoading(with: error) }
          return
        }
        guard !Task.isCancelled else { return }
        let base = Int64(index) * size
        let upper = min(end, base + Int64(bytes.count))
        guard offset < upper else { break }
        data.respond(with: bytes.subdata(in: Int(offset - base)..<Int(upper - base)))
        offset = upper
      }
      request.finishLoading()
    }
  }

  func cancel(_ request: AVAssetResourceLoadingRequest) {
    reading.removeValue(forKey: ObjectIdentifier(request))?.cancel()
  }
}
