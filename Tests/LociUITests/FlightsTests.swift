import AppKit
import LociModel
import Testing

@testable import LociUI

/// FO-S1, FO-S3: a new follow's picture lands where the follow ends up in the row, even while the row slides in.
@MainActor
struct FlightsTests {
  static let follow = FlightMark.follow(EntityID())

  @Test func aPictureLandsWhereItsPlaceComesToRestNotWhereItStartedSliding() async {
    let flights = Flights()
    var frames = [
      CGRect(x: 0, y: -90, width: 64, height: 64), CGRect(x: 0, y: -40, width: 64, height: 64),
      CGRect(x: 0, y: 120, width: 64, height: 64),
    ]
    flights.mark(Self.follow, at: frames.removeFirst())

    let landing = await flights.resting(Self.follow) {
      if !frames.isEmpty { flights.mark(Self.follow, at: frames.removeFirst()) }
    }

    #expect(landing == CGRect(x: 0, y: 120, width: 64, height: 64))
  }

  @Test func aPlaceThatNeverShowsUpTakesNoPicture() async {
    let flights = Flights()

    let landing = await flights.resting(Self.follow) {}

    #expect(landing == nil)
  }

  @Test func aPlaceThatKeepsMovingTakesThePictureWhereItLastWas() async {
    let flights = Flights()
    var y: CGFloat = 0

    let landing = await flights.resting(Self.follow) {
      y += 1
      flights.mark(Self.follow, at: CGRect(x: 0, y: y, width: 64, height: 64))
    }

    #expect(landing?.minY == y)
  }
}
