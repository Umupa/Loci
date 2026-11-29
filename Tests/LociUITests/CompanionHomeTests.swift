import LociModel
import Testing

@testable import LociUI

/// CH-S4, CH-S5: the dot beside the companion's face, and the tabs of its page.
struct CompanionHomeTests {
  @Test func theDotIsGreenWhileTheCompanionIsAwakeOrALittleTired() {
    #expect(PresenceTone(tiredness: .awake, offline: false) == .awake)
    #expect(PresenceTone(tiredness: .tired, offline: false) == .awake)
    #expect(PresenceTone(tiredness: nil, offline: false) == .awake)
  }

  @Test func theDotIsGrayWhileTheCompanionIsSleepyAsleepOrItsMacOffline() {
    #expect(PresenceTone(tiredness: .sleepy, offline: false) == .away)
    #expect(PresenceTone(tiredness: .asleep, offline: false) == .away)
    #expect(PresenceTone(tiredness: .awake, offline: true) == .away)
  }

  @Test func thePageHasTheCompanionsOwnTabsThenItsSettings() {
    #expect(LociTab.groups == [[.soul, .memory, .watch, .diary], [.models, .timers, .connectors, .usage]])
    #expect(Set(LociTab.groups.joined()) == Set(LociTab.allCases))
  }

  @Test func thePageOpensAtTheTabLastLookedAtUnlessItWasOpenedAtOne() {
    #expect(LociTab.opening(asked: nil, remembered: LociTab.diary.rawValue) == .diary)
    #expect(LociTab.opening(asked: .connectors, remembered: LociTab.diary.rawValue) == .connectors)
    #expect(LociTab.opening(asked: nil, remembered: "") == .soul)
    #expect(LociTab.opening(asked: nil, remembered: "gone") == .soul)
  }

  /// CH-S1: the sidebar says what the companion is doing, else that a reply came, else how many new cards wait,
  /// and otherwise nothing.
  @Test func theSidebarLineSaysOnlyWhatIsWorthAGlance() {
    var now = CompanionNow(presence: LociPresence(tiredness: .awake, lastSaid: "先睡吧。"), work: nil, offline: false)
    #expect(now.sidebarLine == nil)
    now.waiting = 2
    #expect(now.sidebarLine == .waiting(2))
    now.replied = true
    #expect(now.sidebarLine == .replied)
    now.work = .reviewing
    #expect(now.sidebarLine == .doing(.reviewing))
  }

  /// CH-S1: a reply is new when it comes while the chat is not on screen, and stops being new once it is.
  @Test func aReplyIsNewOnlyUntilTheChatIsSeen() {
    let before = LociPresence(tiredness: .awake, lastSaid: "在看。")
    let after = LociPresence(tiredness: .awake, lastSaid: "看完了。")
    var reply = UnreadReply()

    reply.presence(from: nil, to: before, chatShown: false)
    #expect(!reply.unread)
    reply.presence(from: before, to: after, chatShown: true)
    #expect(!reply.unread)
    reply.presence(from: before, to: LociPresence(tiredness: .tired, lastSaid: "在看。"), chatShown: false)
    #expect(!reply.unread)
    reply.presence(from: before, to: after, chatShown: false)
    #expect(reply.unread)
    reply.chat(shown: true)
    #expect(!reply.unread)
  }
}
