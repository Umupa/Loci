import Foundation
import LociModel
import Synchronization
import Testing

@testable import LociHost

struct HostBusyTests {
  private static func job(_ stage: Job.Stage, _ state: Job.State) -> Job {
    Job(item: EntityID(), stage: stage, state: state)
  }

  @Test func heavyLibraryWorkHoldsARestart() {
    for stage in [Job.Stage.download, .transcribe, .diarize] {
      #expect(HostBusy.busy(jobs: [Self.job(stage, .running(progress: nil))]) == .library)
    }
  }

  @Test func queuedPausedOrLightJobsDoNotHoldARestart() {
    let jobs = [
      Self.job(.transcribe, .queued), Self.job(.download, .paused(progress: nil)),
      Self.job(.outline, .running(progress: nil)), Self.job(.translate, .running(progress: nil)),
    ]
    #expect(HostBusy.busy(jobs: jobs) == nil)
  }

  @Test func busynessFollowsTheNewHostAfterTheOldOneEnds() async {
    let subscribed = Shared(0)
    let busy = HostBusy.of(jobs: {
      subscribed.change { $0 += 1 }
      return subscribed.value == 1
        ? AsyncStream {
          $0.yield([])
          $0.finish()
        }
        : AsyncStream { $0.yield([Self.job(.transcribe, .running(progress: nil))]) }
    })
    var heard: [Busy?] = []
    for await now in busy {
      heard.append(now)
      if now == .library { break }
    }
    #expect(heard.last == .library)
    #expect(subscribed.value == 2)
  }

  @Test func aSubscriptionThatEndsWithoutDeliveringIsNotMadeAgain() async {
    let subscribed = Shared(0)
    let busy = HostBusy.of(jobs: {
      subscribed.change { $0 += 1 }
      return AsyncStream { $0.finish() }
    })
    for await _ in busy {}
    #expect(subscribed.value == 1)
  }

  @Test func closingTheHostEndsItsSubscriptions() async throws {
    let place = Place()
    defer { place.remove() }
    let world = TestWorld()
    let host = try await LocalHost.start(root: place.root, database: place.database, environment: world.environment)
    var feed = host.subscribe(AllJobs()).makeAsyncIterator()
    _ = await feed.next()
    await host.close()
    #expect(await feed.next() == nil)
  }
}
