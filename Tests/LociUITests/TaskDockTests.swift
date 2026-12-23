import LociModel
import Testing

@testable import LociUI

/// I-S8: the task capsule floats over the gallery while work is under way.
@MainActor
struct TaskDockTests {
  private let failed = Job(item: EntityID(), stage: .extract, state: .failed(Job.Failure(reason: "no text")))
  private let running = Job(item: EntityID(), stage: .fetchPage, state: .running(progress: nil))

  @Test func onlyFailedTasksLeaveNoCapsule() {
    #expect(TaskDock.arrange([failed]) == nil)
    #expect(TaskDock.arrange(jobs: [failed], picking: [:]) == nil)
    #expect(TaskDock.arrange(jobs: [], picking: [EntityID(): .failed("timeout")]) == nil)
  }

  @Test func aFailedTaskWaitsInTheListBehindTheWorkUnderWay() throws {
    let arranged = try #require(TaskDock.arrange([failed, running]))

    #expect(arranged.lead == running)
    #expect(arranged.rest == [failed])
  }

  @Test func keyPointPickingJoinsTheUnifiedDockAndReportsProgress() throws {
    let item = EntityID()
    let picking = KeyPointPicking.running(stage: .analyzing, progress: Fraction(0.6), done: 3, total: 5)
    let arranged = try #require(TaskDock.arrange(jobs: [failed], picking: [item: picking]))

    #expect(arranged.lead == .keyPoints(item: item, picking: picking))
    #expect(arranged.rest == [.job(failed)])
    #expect(TaskDock.overall(arranged.lead, kind: .article) == 0.6)
  }

  @Test func pausedKeyPointPickingKeepsTheDockOpen() throws {
    let item = EntityID()
    let paused = KeyPointPicking.paused(stage: .analyzing, progress: Fraction(0.4), done: 2, total: 5)
    let arranged = try #require(TaskDock.arrange(jobs: [], picking: [item: paused]))

    #expect(arranged.lead == .keyPoints(item: item, picking: paused))
    #expect(arranged.rest.isEmpty)
  }
}
