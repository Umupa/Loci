import Foundation
import LociModel
import Observation
import Synchronization
import Testing

@testable import LociMobileUI

@MainActor
struct MobileShellTests {
  private let machine = Machine(id: MachineID(publicKey: Data("mac".utf8)), name: "MacBook Pro", model: .laptop)

  @Test func aMacBeingDialedAgainCannotTakeChangesAnyMoreThanOneOffline() {
    #expect(MacState(machine: machine, link: .connected(.direct)).isOffline == false)
    #expect(MacState(machine: machine, link: .reconnecting).isOffline)
    #expect(MacState(machine: machine, link: .offline).isOffline)
  }

  @Test func goingBackClosesThePlayerThenTheReading() throws {
    let episode = try Item(id: EntityID(), kind: .audio(duration: nil), title: "E112")
    let article = try Item(id: EntityID(), kind: .article, title: "a")
    let shell = MobileShell()
    shell.open(.read(article, at: nil))
    shell.open(.listen(episode, at: nil))
    #expect(shell.listenOpen)
    shell.back()
    #expect(!shell.listenOpen)
    #expect(shell.reading == .read(article, at: nil))
    shell.back()
    #expect(shell.reading == nil)
  }

  @Test func escapeClosesThePlayerWithoutClosingTheReading() throws {
    let episode = try Item(id: EntityID(), kind: .audio(duration: nil), title: "E112")
    let article = try Item(id: EntityID(), kind: .article, title: "a")
    let shell = MobileShell()
    shell.open(.read(article, at: nil))
    #expect(!shell.canPutAway)

    shell.open(.listen(episode, at: nil))
    #expect(shell.canPutAway)
    shell.putAway()
    #expect(!shell.listenOpen)
    #expect(!shell.canPutAway)
    #expect(shell.reading == .read(article, at: nil))
  }

  @Test func searchingFocusesTheLibrarySearchField() {
    let shell = MobileShell()
    shell.search()
    #expect(shell.searchRequest == 1)
  }

  @Test func librarySearchEditsDoNotInvalidateOverlayObservers() throws {
    let article = try Item(id: EntityID(), kind: .article, title: "a")
    let shell = MobileShell()
    let overlayInvalidations = Mutex(0)
    withObservationTracking {
      _ = shell.reading
      _ = shell.listenOpen
    } onChange: {
      overlayInvalidations.withLock { $0 += 1 }
    }

    shell.libraryQuery = "kernel"
    shell.search()
    #expect(overlayInvalidations.withLock { $0 } == 0)

    shell.open(.read(article, at: nil))
    #expect(overlayInvalidations.withLock { $0 } == 1)
  }
}
