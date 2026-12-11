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

@MainActor
struct WideShellTests {
  static let project = Project(id: EntityID(), name: "投资", createdAt: Timestamp(Date()))

  @Test func besideThePanelsAskingKeepsThePageAndFocusesTheConversation() {
    let shell = MobileShell(tab: .home)
    shell.showsTalk = true
    shell.ask(about: "红利低波")
    #expect(shell.tab == .home)
    #expect(shell.quote == "红利低波")
    #expect(shell.focusRequest == 1)
  }

  @Test func theChatIsAPageOnlyOnThePhone() {
    let phone = MobileShell(tab: .home)
    phone.show(.chat)
    #expect(phone.tab == .chat)

    let wide = MobileShell(tab: .projects, project: Self.project)
    wide.showsTalk = true
    wide.show(.chat)
    #expect(wide.tab == .home)
    #expect(wide.project == nil)
    #expect(wide.focusRequest == 1)
  }

  @Test func goingBackClosesThePlayerBeforeTheProject() {
    let shell = MobileShell(tab: .projects, project: Self.project)
    shell.listenOpen = true
    shell.back()
    #expect(!shell.listenOpen)
    #expect(shell.project != nil)
    shell.back()
    #expect(shell.project == nil)
  }

  @Test func escapeClosesThePlayerThenDropsTheQuoteButNeverLeavesTheProject() {
    let shell = MobileShell(tab: .projects, project: Self.project)
    shell.quote = "红利低波"
    shell.listenOpen = true
    #expect(shell.canPutAway)

    shell.putAway()
    #expect(!shell.listenOpen)
    #expect(shell.quote == "红利低波")
    shell.putAway()
    #expect(shell.quote == nil)
    #expect(!shell.canPutAway)
    shell.putAway()
    #expect(shell.project != nil)
  }

  @Test func theKeyboardSpeaksToTheOpenProjectsConversationOtherwiseTheChat() {
    let shell = MobileShell(tab: .home)
    #expect(shell.conversation == .main)
    shell.project = Self.project
    #expect(shell.conversation == .project(Self.project.id))
  }
}

@MainActor
struct ReadingShellTests {
  @Test func askingAboutAPassageKeepsItForTheAnswerAndALineDoesNot() throws {
    let item = EntityID()
    let passage = Passage(locator: .item(item, .quote(try TextQuote("jailer"))), excerpt: "jailer")
    let shell = MobileShell(tab: .library)
    shell.ask(about: passage)
    #expect(shell.passage == passage)
    #expect(shell.quote == "jailer")
    #expect(shell.tab == .chat)

    shell.ask(about: "红利低波")
    #expect(shell.passage == nil)
  }

  @Test func goingBackClosesThePlayerThenTheReading() throws {
    let episode = try Item(id: EntityID(), kind: .audio(duration: nil), title: "E112")
    let article = try Item(id: EntityID(), kind: .article, title: "a")
    let shell = MobileShell(tab: .library)
    shell.open(.read(article, at: nil))
    shell.open(.listen(episode, at: nil))
    #expect(shell.listenOpen)
    shell.back()
    #expect(!shell.listenOpen)
    #expect(shell.reading == .read(article, at: nil))
    shell.back()
    #expect(shell.reading == nil)
  }

  @Test func searchingTurnsToTheLibrary() {
    let shell = MobileShell(tab: .home)
    shell.search()
    #expect(shell.tab == .library)
    #expect(shell.searchRequest == 1)
  }

  @Test func unrelatedShellUpdatesDoNotInvalidateTabObservers() {
    let shell = MobileShell(tab: .home)
    let tabInvalidations = Mutex(0)
    withObservationTracking {
      _ = shell.tab
    } onChange: {
      tabInvalidations.withLock { $0 += 1 }
    }

    shell.quote = "红利低波"
    shell.libraryQuery = "kernel"
    shell.listenOpen = true
    shell.deckNotice = DeckNotice(card: DeckChoiceTests.card(.new), later: false)
    #expect(tabInvalidations.withLock { $0 } == 0)

    shell.tab = .projects
    #expect(tabInvalidations.withLock { $0 } == 1)
  }

  @Test func conversationStoreKeepsIsRunningStableAcrossStreamingTokens() {
    let store = ConversationStore()
    let startedAt = Timestamp(millisecondsSince1970: 1_000)
    let replyID = EntityID()
    let turn1 = LiveTurn(startedAt: startedAt, messages: [Message(id: replyID, at: startedAt, body: .reply("He"))])
    let turn2 = LiveTurn(startedAt: startedAt, messages: [Message(id: replyID, at: startedAt, body: .reply("Hello"))])

    store.update(.value(Conversation(ref: .main, entries: [], turn: turn1)))
    #expect(store.isRunning)

    let runningInvalidations = Mutex(0)
    withObservationTracking {
      _ = store.isRunning
    } onChange: {
      runningInvalidations.withLock { $0 += 1 }
    }

    store.update(.value(Conversation(ref: .main, entries: [], turn: turn2)))
    #expect(runningInvalidations.withLock { $0 } == 0)

    store.update(.value(Conversation(ref: .main, entries: [], turn: nil)))
    #expect(runningInvalidations.withLock { $0 } == 1)
    #expect(!store.isRunning)
  }
}
