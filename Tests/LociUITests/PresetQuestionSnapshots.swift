import Foundation
import LociModel
import SwiftUI
import Testing

@testable import LociUI

/// PQ-S1–PQ-S3: the preset questions over the side column's field, beside an article, a podcast, a lesson, and a
/// passage picked to ask about.
@MainActor
@Suite(.serialized, .onStage)
struct PresetQuestionSnapshots {
  @Test(arguments: Snapshot.Appearance.allCases, [false, true])
  func sideColumn(appearance: Snapshot.Appearance, english: Bool) async throws {
    let sample = try Sample(problems: false)
    let draft = PassageDraft(
      content: .item(sample.borg.id), locator: sample.notes[0].locator, excerpt: sample.notes[0].excerpt ?? "")
    let running = try sample.conversation()
    let said = Conversation(ref: running.ref, entries: running.entries, turn: nil)
    let view = HStack(spacing: 0) {
      Self.column(Conversation(ref: .item(sample.borg.id), entries: [], turn: nil), scene: .article)
      Self.column(Conversation(ref: .item(EntityID()), entries: [], turn: nil), scene: .podcast)
      Self.column(said, scene: .lesson)
      Self.column(said, scene: .article, draft: draft)
    }
    .lociHost(FakeHost(sample))
    let file = try await Snapshot.render(
      view, named: english ? "preset-questions-en" : "preset-questions", size: CGSize(width: 1440, height: 560),
      appearance: appearance, locale: Locale(identifier: english ? "en" : "zh-Hans"), settle: .milliseconds(700))
    #expect(try Data(contentsOf: file).count > 10_000)
  }

  private static func column(_ conversation: Conversation, scene: ReadingScene, draft: PassageDraft? = nil)
    -> some View
  {
    ConversationView(
      conversation: conversation, draft: .constant(draft), revealPassage: { _ in },
      send: { (_: String, _: Passage?) async throws(HostError) -> Done in Done() }, stop: {}, scale: .companion,
      scene: scene
    )
    .frame(width: 360)
    .overlay(alignment: .leading) { Rectangle().fill(Palette.lineStrong).frame(width: Size.hairline) }
  }
}
