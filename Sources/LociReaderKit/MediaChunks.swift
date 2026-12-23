import Foundation
import LociModel

/// The bytes of media on another Mac in whole chunks, each read from its host once while it is kept. Through the
/// relay every read costs a round trip whatever its size, so the chunks after the one asked for are read at the
/// same time rather than one after another, and the first is read before the player asks. A read that fails on the
/// way, as when the relay drops for a moment, is tried again a few times, waiting longer each time.
actor MediaChunks {
  /// How many chunks are read at once from the one asked for.
  static let ahead = 3
  /// How many chunks are kept, the ones read longest ago going first.
  static let kept = 8
  /// How long to wait before each new try of a read that failed on the way.
  static let waits: [Duration] = [.milliseconds(500), .seconds(1), .seconds(2)]

  private let size: Int
  private let byteCount: Int64
  private let read: @Sendable (Int64, Int) async throws(HostError) -> Data
  private let wait: @Sendable (Duration) async -> Void
  private var reads: [Int: Task<Result<Data, HostError>, Never>] = [:]
  private var order: [Int] = []

  /// `wait` passes the time between tries.
  init(
    size: Int, byteCount: Int64,
    wait: @escaping @Sendable (Duration) async -> Void = { try? await Task.sleep(for: $0) },
    read: @escaping @Sendable (Int64, Int) async throws(HostError) -> Data
  ) {
    self.size = size
    self.byteCount = byteCount
    self.wait = wait
    self.read = read
  }

  /// Starts reading the opening chunks before the player asks for its first bytes.
  func prefetchInitial() {
    for index in 0..<Self.ahead { start(index) }
  }

  /// Whether a read that failed this way may work if tried again: not when the file or the command is not there.
  static func passes(_ error: HostError) -> Bool {
    switch error {
    case .offline, .storage: true
    case .notFound, .alreadyExists, .invalidFile, .invalidRequest, .olderMac, .unsupportedBook: false
    }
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
    let wait = wait
    reads[index] = Task { () -> Result<Data, HostError> in
      var waits = Self.waits[...]
      while true {
        do throws(HostError) {
          return .success(try await read(offset, length))
        } catch {
          guard Self.passes(error), !Task.isCancelled, let next = waits.popFirst() else { return .failure(error) }
          await wait(next)
        }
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
      reads.removeValue(forKey: order.removeFirst())?.cancel()
    }
  }
}
