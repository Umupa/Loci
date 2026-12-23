import FluidAudio
import Foundation
import Synchronization
import whisper

/// Caches loaded whisper.cpp contexts with exclusive checkout and a 120-second idle TTL so consecutive
/// transcriptions skip multi-second model loading and Metal pipeline compilation.
final class SpeechModelCache: Sendable {
  static let shared = SpeechModelCache()
  private static let idleTTL: Duration = .seconds(120)

  private struct CachedContext {
    let path: String
    let address: UInt
    var lastUsed: ContinuousClock.Instant
  }

  private struct State {
    var idle: [CachedContext] = []
    var sweeper: Task<Void, Never>?
  }

  private let state = Mutex<State>(State())

  /// Borrows a cached context for `model` if one is idle, otherwise initializes a new one with GPU + FlashAttention.
  func checkout(model: URL) throws(TranscribeError) -> OpaquePointer {
    let path = model.path(percentEncoded: false)
    let reused: UInt? = state.withLock { state in
      guard let index = state.idle.firstIndex(where: { $0.path == path }) else { return nil }
      return state.idle.remove(at: index).address
    }
    if let reused, let pointer = OpaquePointer(bitPattern: reused) {
      return pointer
    }
    var params = whisper_context_default_params()
    params.use_gpu = true
    params.flash_attn = true
    guard let context = whisper_init_from_file_with_params(path, params) else {
      throw TranscribeError(reason: "the speech model could not be loaded; download it again")
    }
    return context
  }

  /// Returns `context` to the idle pool for reuse up to the idle TTL, freeing older models if more than one is kept.
  func checkin(_ context: OpaquePointer, for model: URL) {
    let path = model.path(percentEncoded: false)
    let now = ContinuousClock.now
    let evicted: [UInt] = state.withLock { state in
      var toFree: [UInt] = []
      while state.idle.count >= 1 {
        toFree.append(state.idle.removeFirst().address)
      }
      state.idle.append(CachedContext(path: path, address: UInt(bitPattern: context), lastUsed: now))
      if state.sweeper == nil {
        state.sweeper = Task { [weak self] in
          await self?.sweepLoop()
        }
      }
      return toFree
    }
    for address in evicted {
      if let pointer = OpaquePointer(bitPattern: address) { whisper_free(pointer) }
    }
  }

  /// Frees every cached context immediately.
  func clear() {
    let evicted: [UInt] = state.withLock { state in
      state.sweeper?.cancel()
      state.sweeper = nil
      let all = state.idle.map(\.address)
      state.idle.removeAll()
      return all
    }
    for address in evicted {
      if let pointer = OpaquePointer(bitPattern: address) { whisper_free(pointer) }
    }
  }

  private func sweepLoop() async {
    while !Task.isCancelled {
      try? await Task.sleep(for: .seconds(30))
      guard !Task.isCancelled else { return }
      let now = ContinuousClock.now
      let (expired, shouldStop): ([UInt], Bool) = state.withLock { state in
        var toFree: [UInt] = []
        state.idle.removeAll { entry in
          if now - entry.lastUsed >= Self.idleTTL {
            toFree.append(entry.address)
            return true
          }
          return false
        }
        let empty = state.idle.isEmpty
        if empty { state.sweeper = nil }
        return (toFree, empty)
      }
      for address in expired {
        if let pointer = OpaquePointer(bitPattern: address) { whisper_free(pointer) }
      }
      if shouldStop { return }
    }
  }
}

/// Caches CoreML diarizer models across consecutive episodes with a 120-second idle TTL.
actor DiarizerModelCache {
  static let shared = DiarizerModelCache()
  private static let idleTTL: Duration = .seconds(120)

  private var cachedPath: String?
  private var cachedModels: OfflineDiarizerModels?
  private var expiryTask: Task<Void, Never>?

  func load(from folder: URL, progress: @escaping @Sendable (Double) -> Void) async throws -> OfflineDiarizerModels {
    let path = folder.path(percentEncoded: false)
    if cachedPath == path, let models = cachedModels {
      scheduleExpiry()
      return models
    }
    let models = try await OfflineDiarizerModels.load(from: folder) { update in
      if case .downloading = update.phase { progress(update.fractionCompleted) }
    }
    cachedPath = path
    cachedModels = models
    scheduleExpiry()
    return models
  }

  private func scheduleExpiry() {
    expiryTask?.cancel()
    expiryTask = Task { [weak self] in
      try? await Task.sleep(for: Self.idleTTL)
      guard !Task.isCancelled else { return }
      await self?.evict()
    }
  }

  private func evict() {
    cachedPath = nil
    cachedModels = nil
    expiryTask = nil
  }
}
