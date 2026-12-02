import Foundation
import LociModel
import SwiftUI
import Testing

@testable import LociUI

/// FB-S12: what was written on the feedback card stays until it is sent.
@MainActor
struct FeedbackFormTests {
  @Test func aCardPutAwayKeepsWhatWasWrittenOnIt() {
    let session = FeedbackSession(desk: NoFeedbackDesk(), draft: Self.draft(), defaults: Self.defaults())
    let written = FeedbackForm(kind: .feature, title: "Keep the form", details: "- one\n- two", added: [Data([1, 2])])
    session.keep(written)
    session.cancel()

    #expect(session.draft == nil)
    #expect(session.form == written)
  }

  @Test func whatWasWrittenComesBackAfterLociOpensAgain() {
    let defaults = Self.defaults()
    FeedbackSession(desk: NoFeedbackDesk(), defaults: defaults)
      .keep(FeedbackForm(kind: .design, title: "Spacing", details: "**too tight**", added: [Data([1])]))

    let reopened = FeedbackSession(desk: NoFeedbackDesk(), defaults: defaults)

    #expect(reopened.form == FeedbackForm(kind: .design, title: "Spacing", details: "**too tight**"))
  }

  @Test func feedbackThatBecameAnIssueLeavesTheNextCardEmpty() async throws {
    let defaults = Self.defaults()
    let session = FeedbackSession(desk: Desk(outcome: .opened(Self.issue)), draft: Self.draft(), defaults: defaults)
    let written = FeedbackForm(kind: .bug, title: "Crash", details: "on open")
    session.keep(written)

    session.send(FeedbackWriting(form: written, boxes: [], keepsScreen: false))

    try await eventually("the card put away") { session.draft == nil }
    #expect(session.form.isBlank)
    #expect(FeedbackSession(desk: NoFeedbackDesk(), defaults: defaults).form.isBlank)
  }

  @Test func feedbackKeptToSendLaterLeavesTheNextCardEmpty() async throws {
    let session = FeedbackSession(desk: Desk(outcome: .waiting), draft: Self.draft(), defaults: Self.defaults())
    let written = FeedbackForm(title: "Offline")
    session.keep(written)

    session.send(FeedbackWriting(form: written, boxes: [], keepsScreen: false))

    try await eventually("the card waiting") { session.draft?.state == .waiting }
    #expect(session.form.isBlank)
  }

  @Test func feedbackThatCouldNotBeKeptIsStillWrittenWhenTheCardOpensAgain() async throws {
    let session = FeedbackSession(desk: Desk(outcome: .lost), draft: Self.draft(), defaults: Self.defaults())
    let written = FeedbackForm(kind: .performance, title: "Slow", details: "scrolling")
    session.keep(written)

    session.send(FeedbackWriting(form: written, boxes: [], keepsScreen: false))
    try await eventually("the card lost") { session.draft?.state == .lost }
    session.cancel()

    #expect(session.form == written)
  }

  private static let issue = URL(string: "https://github.com/o/r/issues/60")!

  private static func defaults() -> UserDefaults {
    let name = "FeedbackFormTests-\(UUID().uuidString)"
    return UserDefaults(suiteName: name)!
  }

  private static func draft() -> FeedbackDraft {
    let context = CGContext(
      data: nil, width: 4, height: 4, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    return FeedbackDraft(
      picture: context!.makeImage()!,
      window: FeedbackWindow(place: "talk", machine: nil, width: 4, height: 4, dark: false))
  }

  private struct Desk: FeedbackDesk {
    let outcome: FeedbackOutcome

    func file(_ feedback: Feedback) async -> FeedbackOutcome { outcome }

    func sentLater() -> AsyncStream<URL> { AsyncStream { $0.finish() } }
  }
}
