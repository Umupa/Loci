import Foundation
import LociMedia
import LociModel
import LociStore
import Synchronization
import Testing

@testable import LociHost

struct TranscriptThrottleTests {
  @Test func heardTranscriptBatchesDiskWritesAndEmitsItemMedia() async throws {
    let world = MediaWorld()
    defer { world.place.remove() }
    let item = try Item(
      id: world.world.nextID(), kind: .audio(duration: .seconds(600)), title: "Long Podcast",
      source: Links.url("https://example.com/pod.mp3"))
    try world.place.store.addPending(item)
    let changes = Mutex<[Set<ContentChange>]>([])
    let database = try StoreDatabase.open(at: world.place.database)
    let environment = world.environment(transcriber: FakeTranscriber([]), agent: false)
    let context = LibraryContext(
      store: world.place.store, database: database, environment: environment,
      equipment: Equipment(environment: environment, notify: { _ in }),
      streams: StreamCache(), probes: Probes(), covers: LibraryCovers(store: world.place.store, network: world.network),
      models: ModelServices(store: world.place.store, environment: environment),
      notify: { batch in changes.withLock { $0.append(batch) } })

    let heard = HeardTranscript(
      language: "en", model: .recommended, segments: [], item: item.id, context: context, flushInterval: .seconds(60))
    let base = ContinuousClock.now
    for index in 0..<45 {
      let start = Duration.seconds(index * 2)
      let words = [
        SpokenWord(text: " Sentence", start: start, end: start + .milliseconds(500)),
        SpokenWord(text: " \(index).", start: start + .milliseconds(500), end: start + .seconds(1)),
      ]
      try await heard.heard(words, now: base + .milliseconds(index * 10))
    }
    try await heard.finish()

    let saves = await heard.saveCount
    #expect(saves <= 6)
    let saved = try #require(try world.place.store.transcript(of: item.id))
    #expect(saved.segments.count == 45)
    let notified = changes.withLock { $0 }
    #expect(notified.allSatisfy { $0 == [.itemMedia(item.id)] })
  }
}
