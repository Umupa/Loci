import Foundation
import LociModel
import Testing

@testable import LociGlance

/// IP-S68: a push that arrives while the app is not running changes what the widgets and the countdown read.
struct GlancePushTests {
  static let fingerprint = Samples.mac.id.fingerprint

  static func push(
    _ kind: PushMessage.Kind, title: String = "Loci", sentAt: Timestamp = Samples.at(minutes: 5)
  ) -> PushMessage {
    PushMessage(
      id: EntityID(), kind: kind, title: title, body: "E2B 回信", sentAt: sentAt,
      expires: Timestamp(millisecondsSince1970: sentAt.millisecondsSince1970 + 3_600_000))
  }

  static func card(deadline: Timestamp?, id: EntityID = EntityID()) -> PushMessage.Kind {
    .card(id, version: 1, home: .chat, deadline: deadline)
  }

  @Test func aCardWithADeadlineJoinsTheDeadlinesSoonestFirst() throws {
    let later = Samples.card("later", deadline: Samples.at(minutes: 300))
    let id = EntityID()
    let push = Self.push(Self.card(deadline: Samples.at(minutes: 90), id: id))

    let opened = try #require(Samples.glance([], cards: [later]).opening(push, from: Self.fingerprint))

    #expect(opened.deadlines.map(\.id) == [id, later.id])
    #expect(
      opened.deadlines.first
        == GlanceDeadline(id: id, what: "E2B 回信", deadline: Samples.at(minutes: 90), since: push.sentAt))
  }

  @Test func aCardAlreadyCountedIsNotCountedTwice() {
    let card = Samples.card("reply", deadline: Samples.at(minutes: 90))
    let push = Self.push(Self.card(deadline: Samples.at(minutes: 90), id: card.id))

    #expect(Samples.glance([], cards: [card]).opening(push, from: Self.fingerprint) == nil)
  }

  @Test func aCardWithoutADeadlineOrPastItChangesNothing() {
    let glance = Samples.glance([])

    #expect(glance.opening(Self.push(Self.card(deadline: nil)), from: Self.fingerprint) == nil)
    #expect(glance.opening(Self.push(Self.card(deadline: Samples.at(minutes: 1))), from: Self.fingerprint) == nil)
  }

  @Test func aCardTakenBackLeavesTheDeadlines() throws {
    let card = Samples.card("reply", deadline: Samples.at(minutes: 90))
    let glance = Samples.glance([], cards: [card])

    let opened = try #require(glance.opening(Self.push(.withdraw(card.id)), from: Self.fingerprint))

    #expect(opened.deadlines.isEmpty)
    #expect(glance.opening(Self.push(.withdraw(EntityID())), from: Self.fingerprint) == nil)
  }

  @Test func theCompanionsNewNameIsShown() throws {
    let push = Self.push(.reply(.main), title: "Kern")

    #expect(try #require(Samples.glance([]).opening(push, from: Self.fingerprint)).companion == "Kern")
    #expect(Samples.glance([]).opening(Self.push(.reply(.main)), from: Self.fingerprint) == nil)
  }

  @Test func aPushOlderThanWhatTheAppWroteChangesNothing() {
    let push = Self.push(Self.card(deadline: Samples.at(minutes: 90)), title: "Kern", sentAt: Samples.at(minutes: -1))

    #expect(Samples.glance([]).opening(push, from: Self.fingerprint) == nil)
  }

  @Test func anotherMacsPushChangesNothing() {
    let push = Self.push(Self.card(deadline: Samples.at(minutes: 90)), title: "Kern")

    #expect(Samples.glance([]).opening(push, from: "another") == nil)
  }

  @Test func whatTheAppWroteStaysAsItWas() throws {
    let glance = Samples.glance(
      [.panel(Samples.panel("desk", rows: [.sentence("s")]))], avatar: Data(count: 10))

    let opened = try #require(glance.opening(Self.push(.reply(.main), title: "Kern"), from: Self.fingerprint))

    #expect(opened.panels == glance.panels)
    #expect(opened.avatar == glance.avatar)
    #expect(opened.online == glance.online)
    #expect(opened.writtenAt == glance.writtenAt)
  }
}
