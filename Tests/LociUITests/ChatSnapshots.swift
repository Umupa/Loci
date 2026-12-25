import AppKit
import Foundation
import LociModel
import SwiftUI
import Testing

@testable import LociUI

/// The chat beside an item: empty with questions to start, an answer being written, a failed answer, and no model
/// service; in light and dark.
@MainActor
@Suite(.serialized, .onStage)
struct ChatSnapshots {
  static let saved = Timestamp(millisecondsSince1970: 1_763_338_000_000)

  static func said(_ role: ChatMessage.Role, _ text: String) -> ChatMessage {
    ChatMessage(id: EntityID(), role: role, text: text, at: saved)
  }

  static let answered = """
    It explains why the scheduler stays fast as a cluster grows: it **stops looking** once it has found enough \
    feasible nodes, instead of scoring every one.

    - Filtering keeps only nodes that can run the pod.
    - Scoring ranks a sample of them, not all of them.
    - The cost is an answer that is good, not perfect — on purpose [11:46].
    """

  static let conversation = [
    said(.reader, "这一段的核心观点是什么？"), said(.model, answered), said(.reader, "那抢占是在什么时候发生的？"),
  ]

  /// CH-S1: the chat page beside a video, empty, with questions to start where the first would go.
  @Test(arguments: Snapshot.Appearance.allCases)
  func empty(appearance: Snapshot.Appearance) async throws {
    let library = try SampleLibrary()
    try await LibrarySnapshots.shoot(
      "chat-empty", library, at: LibrarySnapshots.reading(library.video.id), appearance: appearance,
      standIns: StandIns(moment: MediaMoment(panel: .chat)), defaults: KeyPointSnapshots.defaults())
  }

  /// CH-S2: a question, its answer set from Markdown, and the next answer being written.
  @Test(arguments: Snapshot.Appearance.allCases)
  func writing(appearance: Snapshot.Appearance) async throws {
    try await Self.shoot(
      "chat-writing", messages: Self.conversation,
      answer: .writing("Preemption happens only when **no node** fits the pod. The scheduler then looks for"),
      appearance: appearance)
  }

  /// CH-S4: an answer that did not come says why in one line, with trying again.
  @Test(arguments: Snapshot.Appearance.allCases)
  func failed(appearance: Snapshot.Appearance) async throws {
    try await Self.shoot(
      "chat-failed", messages: Self.conversation,
      answer: .failed("The model service said 401: invalid API key."), appearance: appearance)
  }

  /// CH-S5: no model service; one quiet line sets it up in place of the field.
  @Test(arguments: Snapshot.Appearance.allCases)
  func unconfigured(appearance: Snapshot.Appearance) async throws {
    try await Self.shoot("chat-unconfigured", messages: [], answer: nil, models: .none, appearance: appearance)
  }

  /// CH-S1 in English, empty, beside an article.
  @Test(arguments: Snapshot.Appearance.allCases)
  func emptyInEnglish(appearance: Snapshot.Appearance) async throws {
    try await Self.shoot("chat-empty-en", messages: [], answer: nil, article: true, appearance: appearance)
  }

  private static func shoot(
    _ name: String, messages: [ChatMessage], answer: ChatAnswer?, models: ModelOptions = .sample,
    article: Bool = false, appearance: Snapshot.Appearance
  ) async throws {
    let library = try SampleLibrary()
    let view = ChatPanel(item: article ? library.article : library.video)
      .padding(.top, Spacing.m)
      .background(Palette.canvas)
      .lociHost(
        FakeHost(
          try Sample(problems: false), library: library, modelOptions: models, chat: (messages, answer)))
    let file = try await Snapshot.render(
      view, named: name, size: CGSize(width: Size.mediaPanel, height: 680), appearance: appearance,
      locale: Locale(identifier: article ? "en" : "zh-Hans"))
    #expect(try Data(contentsOf: file).count > 10_000)
  }
}

