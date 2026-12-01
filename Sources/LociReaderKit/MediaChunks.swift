import Foundation
import LociModel

/// The bytes of media on another Mac in whole chunks, each read from its host once while it is kept. Through the
/// relay every read costs a round trip whatever its size, so the chunks after the one asked for are read at the
/// same time rather than one after another, and the first is read before the player asks.
@MainActor
final class MediaChunks {
  /// How many chunks are read at once from the one asked for.
  static let ahead = 3
  /// How many chunks are kept, the ones read longest ago going first.
  static let kept = 8

  private let size: Int
  private let byteCount: Int64
  private let read: @Sendable (Int64, Int) async throws(HostError) -> Data
  private var reads: [Int: Task<Result<Data, HostError>, Never>] = [:]
  private var order: [Int] = []

  init(size: Int, byteCount: Int64, read: @escaping @Sendable (Int64, Int) async throws(HostError) -> Data) {
    self.size = size
    self.byteCount = byteCount
    self.read = read
  }

  /// The chunks a range of bytes falls in; `nil` for a range with nothing in it.
  static func covering(from start: Int64, to end: Int64, size: Int) -> ClosedRange<Int>? {
    guard end > start else { return nil }
    return Int(start / Int64(size))...Int((end - 1) / Int64(size))
  }

  /// The chunk at `index`, read once and kept; the next ones up to `last` start reading too.
  func chunk(_ index: Int, readingAheadTo last: Int) async throws(HostError) -> Data {
    for ahead in index...min(last, index + Self.ahead - 1) { start(ahead) }
    guard let reading = reads[index] else { throw .notFound("chunk \(index)") }
    return try await reading.value.get()
  }

  /// Starts reading the chunk at `index` unless it is kept or on its way.
  func start(_ index: Int) {
    let offset = Int64(index) * Int64(size)
    guard reads[index] == nil, offset < byteCount else { return }
    let length = Int(min(Int64(size), byteCount - offset))
    let read = read
    reads[index] = Task { () -> Result<Data, HostError> in
      do throws(HostError) {
        return .success(try await read(offset, length))
      } catch {
        return .failure(error)
      }
    }
    order.append(index)
    forgetOldest()
  }

  /// A chunk whose read failed is read again the next time it is asked for.
  func forget(_ index: Int) {
    reads[index] = nil
    order.removeAll { $0 == index }
  }

  private func forgetOldest() {
    while order.count > Self.kept {
      reads[order.removeFirst()] = nil
    }
  }
}
