import AVFoundation
import LociModel
import UniformTypeIdentifiers

/// Media downloaded on another Mac, played by asking its host for each range of bytes the player wants.
///
/// The player reads through a scheme of its own, so every request comes here instead of to the network. The
/// host is asked for whole chunks (`MediaChunks`), and each request is answered from them. A request the player
/// gives up on, as when the reader jumps elsewhere, stops being answered.
@MainActor
public final class RangedMedia: NSObject, AVAssetResourceLoaderDelegate {
  public static let scheme = "loci-media"
  /// How much one command asks for, so a long read can be given up part way and the player can start early.
  public static let chunk = 512 * 1024

  private let info: MediaFileInfo
  private let url: URL
  private let chunks: MediaChunks
  private var reading: [ObjectIdentifier: Task<Void, Never>] = [:]

  /// The extension of the file on the other Mac, which says what is in it.
  public nonisolated var fileExtension: String { info.fileExtension }

  public init?(item: EntityID, info: MediaFileInfo, host: any LociModel.Host) {
    var parts = URLComponents()
    parts.scheme = Self.scheme
    parts.host = "item"
    parts.path = "/\(item).\(info.fileExtension)"
    guard let url = parts.url else { return nil }
    self.info = info
    self.url = url
    chunks = MediaChunks(size: Self.chunk, byteCount: info.byteCount) { offset, length throws(HostError) in
      try await host.run(ReadMediaBytes(item: item, offset: offset, length: length))
    }
  }

  /// An asset whose bytes all come through this object, which the asset keeps for as long as it plays. The
  /// first chunks start reading at once, before the player asks for its first bytes and then for the rest.
  public func asset() -> AVURLAsset {
    for index in 0..<MediaChunks.ahead { chunks.start(index) }
    let asset = AVURLAsset(url: url)
    asset.resourceLoader.setDelegate(self, queue: DispatchQueue.main)
    return asset
  }

  /// The ranges to read for a whole download: from `start` to `end`, a chunk at a time.
  public static func chunks(from start: Int64, to end: Int64) -> [(offset: Int64, length: Int)] {
    stride(from: start, to: end, by: chunk).map { offset in (offset, Int(min(Int64(chunk), end - offset))) }
  }

  public nonisolated func resourceLoader(
    _ resourceLoader: AVAssetResourceLoader,
    shouldWaitForLoadingOfRequestedResource loadingRequest: AVAssetResourceLoadingRequest
  ) -> Bool {
    MainActor.assumeIsolated { start(loadingRequest) }
    return true
  }

  public nonisolated func resourceLoader(
    _ resourceLoader: AVAssetResourceLoader, didCancel loadingRequest: AVAssetResourceLoadingRequest
  ) {
    MainActor.assumeIsolated { reading.removeValue(forKey: ObjectIdentifier(loadingRequest))?.cancel() }
  }

  private func start(_ request: AVAssetResourceLoadingRequest) {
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
    let size = Int64(Self.chunk)
    reading[key] = Task { [chunks] in
      defer { reading[key] = nil }
      var offset = data.currentOffset
      guard let needed = MediaChunks.covering(from: offset, to: end, size: Self.chunk) else {
        return request.finishLoading()
      }
      for index in needed {
        let bytes: Data
        do throws(HostError) {
          bytes = try await chunks.chunk(index, readingAheadTo: needed.upperBound)
        } catch {
          chunks.forget(index)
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
}
