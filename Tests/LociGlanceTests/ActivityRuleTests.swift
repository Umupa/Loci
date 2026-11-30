import Foundation
import LociModel
import Testing

@testable import LociGlance

/// When the live activities start and end.
struct ActivityRuleTests {
  static func deadline(_ minutes: Int64, _ what: String = "x") -> GlanceDeadline {
    GlanceDeadline(id: EntityID(), what: what, deadline: Samples.at(minutes: minutes), since: Samples.at(minutes: -60))
  }

  @Test func theSoonestDeadlineStillAheadWithinADayIsCountedDown() {
    let soon = Self.deadline(200, "soon")
    let picked = DeadlinePick.next(
      [Self.deadline(-5, "past"), Self.deadline(600, "later"), soon, Self.deadline(25 * 60, "tomorrow")],
      at: Samples.now)

    #expect(picked == soon)
  }

  @Test func nothingIsCountedDownWhenEveryDeadlineIsPastOrFar() {
    #expect(DeadlinePick.next([Self.deadline(-1), Self.deadline(24 * 60 + 1)], at: Samples.now) == nil)
  }

  @Test func aTurnStartingWhileTheAppIsOpenStartsTheActivity() {
    let start = Samples.at(minutes: 0)
    #expect(ReplyActivityRule.step(shown: nil, turn: start, active: true, at: Samples.now) == .start(start))
    #expect(ReplyActivityRule.step(shown: nil, turn: start, active: false, at: Samples.now) == .none)
    #expect(ReplyActivityRule.step(shown: start, turn: start, active: true, at: Samples.now) == .none)
  }

  @Test func theActivityEndsWithItsTurnOrAfterTenMinutes() {
    let start = Samples.at(minutes: 0)
    #expect(ReplyActivityRule.step(shown: start, turn: nil, active: true, at: Samples.now) == .end)
    #expect(ReplyActivityRule.step(shown: start, turn: start, active: true, at: Samples.at(minutes: 11)) == .end)
    #expect(ReplyActivityRule.ends(startedAt: start) == Samples.at(minutes: 10))
  }

  @Test func aNewTurnAfterAnotherStartsAgain() {
    let first = Samples.at(minutes: -3)
    let second = Samples.at(minutes: 0)
    #expect(ReplyActivityRule.step(shown: first, turn: second, active: true, at: Samples.now) == .start(second))
  }
}
