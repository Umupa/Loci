import Foundation
import LociReaderKit
import Observation
import Synchronization
import Testing

@MainActor
struct PlayerClockTests {
  @Test func currentTimeStaysInSyncWithTimeWithoutRegisteringObservation() {
    let player = Player(start: .seconds(12), length: .seconds(120))
    #expect(player.currentTime == .seconds(12))

    let invalidated = Mutex(false)
    withObservationTracking {
      _ = player.currentTime
    } onChange: {
      invalidated.withLock { $0 = true }
    }

    player.seek(to: .seconds(45))
    #expect(player.time == .seconds(45))
    #expect(player.currentTime == .seconds(45))
    #expect(!invalidated.withLock { $0 })
  }
}
