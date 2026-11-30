import Foundation
import LociModel
import Testing

@testable import LociMobileUI

@MainActor
struct MobileShellTests {
  private let machine = Machine(id: MachineID(publicKey: Data("mac".utf8)), name: "MacBook Pro", model: .laptop)

  @Test func aMacBeingDialedAgainCannotTakeChangesAnyMoreThanOneOffline() {
    #expect(MacState(machine: machine, link: .connected).isOffline == false)
    #expect(MacState(machine: machine, link: .reconnecting).isOffline)
    #expect(MacState(machine: machine, link: .offline).isOffline)
  }

  @Test func askingAboutALineCarriesItToTheChatAboveTheComposer() {
    let shell = MobileShell(tab: .home)
    shell.newPanel()
    shell.ask(about: "红利低波 1.284 +1.12%")
    #expect(shell.tab == .chat)
    #expect(shell.quote == "红利低波 1.284 +1.12%")
    #expect(shell.makingPanel == false)
  }

  @Test func askingFromAProjectPageLeavesItForTheChat() {
    let shell = MobileShell(tab: .projects, project: Project(id: EntityID(), name: "投资", createdAt: Timestamp(Date())))
    shell.ask(about: "红利低波")
    #expect(shell.project == nil)
    #expect(shell.tab == .chat)
  }
}
