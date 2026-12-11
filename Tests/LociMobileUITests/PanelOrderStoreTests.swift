import Foundation
import LociModel
import Synchronization
import Testing

@testable import LociMobileUI

struct PanelOrderStoreTests {
  @Test func reordersPersistInSubmissionOrderAcrossViewRecreationsAndStores() async {
    let queue = PanelOrderStore()
    let macA = RecordingPanelOrdering()
    let macB = RecordingPanelOrdering()
    let project = Home.project(EntityID())

    let first: [PanelPlace] = [.panel("b"), .panel("a")]
    let second: [PanelPlace] = [.panel("c"), .panel("b"), .panel("a")]
    let third: [PanelPlace] = [.reading, .panel("c"), .panel("b")]
    let afterReopen: [PanelPlace] = [.panel("a"), .reading, .panel("c")]
    let otherMacOrder: [PanelPlace] = [.panel("z"), .panel("y")]

    queue.keep(first, of: .chat, in: macA)
    queue.keep(second, of: .chat, in: macA)
    queue.keep(third, of: .chat, in: macA)
    #expect(await queue.load(from: macA, home: .chat) == third)

    queue.keep(afterReopen, of: .chat, in: macA)
    queue.keep(otherMacOrder, of: .chat, in: macB)
    queue.keep(first, of: project, in: macA)

    #expect(await queue.load(from: macA, home: .chat) == afterReopen)
    #expect(await queue.load(from: macB, home: .chat) == otherMacOrder)
    #expect(await queue.load(from: macA, home: project) == first)
    #expect(macA.history(of: .chat) == [first, second, third, afterReopen])
    #expect(macB.history(of: .chat) == [otherMacOrder])
  }
}

private final class RecordingPanelOrdering: PanelOrdering {
  private struct State {
    var current: [Home: [PanelPlace]] = [:]
    var writes: [Home: [[PanelPlace]]] = [:]
  }

  private let state = Mutex(State())

  func order(of home: Home) -> [PanelPlace] {
    state.withLock { $0.current[home] ?? [] }
  }

  func keep(_ order: [PanelPlace], of home: Home) throws {
    state.withLock { state in
      state.current[home] = order
      state.writes[home, default: []].append(order)
    }
  }

  func history(of home: Home) -> [[PanelPlace]] {
    state.withLock { $0.writes[home] ?? [] }
  }
}
