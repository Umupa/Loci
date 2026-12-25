import Foundation
import LociMedia
import LociModel
import LociStore

/// What a host takes from the outside world, so tests can choose it.
public struct HostEnvironment: Sendable {
  public let newID: @Sendable () -> EntityID
  public let now: @Sendable () -> Timestamp
  /// How deleted items leave the disk.
  public let discard: Discard
  /// When to check whether followed channels and shows are due: every minute in the app.
  public let ticks: @Sendable () -> AsyncStream<Void>
  /// The programs, network and recognizer the library uses to fetch and transcribe.
  public let media: MediaEnvironment
  public let modelKeys: (any ModelKeyStore)?
  public let modelClient: ModelClient
  public let modelParallelism: Int
  /// What writes translations, chapters, tidying, speaker names and key points with a model service; `nil`
  /// asks the service itself through `modelClient`.
  public let modelWriter: (@Sendable (ModelService) -> any TranscriptAgent)?
  public let relayCoordinator: RelayCoordinator?

  public init(
    newID: @escaping @Sendable () -> EntityID, now: @escaping @Sendable () -> Timestamp,
    discard: Discard,
    ticks: @escaping @Sendable () -> AsyncStream<Void> = { AsyncStream { $0.finish() } },
    media: MediaEnvironment = .disconnected,
    modelKeys: (any ModelKeyStore)? = nil, modelClient: ModelClient = ModelClient(), modelParallelism: Int = 10,
    modelWriter: (@Sendable (ModelService) -> any TranscriptAgent)? = nil,
    relayCoordinator: RelayCoordinator? = nil
  ) {
    self.newID = newID
    self.now = now
    self.discard = discard
    self.ticks = ticks
    self.media = media
    self.modelKeys = modelKeys
    self.modelClient = modelClient
    self.modelParallelism = max(1, modelParallelism)
    self.modelWriter = modelWriter
    self.relayCoordinator = relayCoordinator
  }

  /// The real clock, fresh identifiers, the Trash, the media tools on this Mac, and the secrets in `secrets`.
  public static func system(secrets: Secrets) -> HostEnvironment {
    HostEnvironment(
      newID: { EntityID() }, now: { Timestamp(.now) }, discard: .toTrash, ticks: { everyMinute() },
      media: .system(), modelKeys: secrets.folder, relayCoordinator: .system)
  }

  private static func everyMinute() -> AsyncStream<Void> {
    AsyncStream { continuation in
      let task = Task {
        while !Task.isCancelled {
          continuation.yield()
          try? await Task.sleep(for: .seconds(60))
        }
        continuation.finish()
      }
      continuation.onTermination = { _ in task.cancel() }
    }
  }
}
