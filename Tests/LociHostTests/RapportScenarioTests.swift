import Foundation
import LociModel
import LociStore
import Testing

@testable import LociHost

/// RA-S1 to RA-S6: what the person corrected is heard where it was said, the review turns it into the rapport,
/// and every conversation is given the rapport.
@Suite(.timeLimit(.minutes(1)))
struct RapportScenarioTests {
  static let review = MemoryScenarioTests.review
  static let rule = "- 解释新东西先给一个画面，再上术语。〔你说的〕2025-11-14 09:24「能否通俗一点」"

  private func reviewPrompt(_ world: TestWorld) throws -> String {
    try #require(world.agent.prompts.last { $0.hasPrefix(Self.review) })
  }

  private func write(_ text: String, to path: String, in place: Place) throws {
    let url = place.root.appending(path: "agent/\(path)")
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data(text.utf8).write(to: url)
  }

  private func saveRapport(_ text: String, in place: Place) throws {
    try place.store.saveAgentText(text, as: .rapport)
  }

  @Test func everyConversationIsGivenTheRapportAndAProjectsIsTheChats() async throws {
    try await withHost(agent: ProjectScenarioTests.agent) { host, place, world in
      try saveRapport("# Rapport\n\n## How\n\(Self.rule)\n", in: place)

      _ = try await host.run(SendMessage(to: .main, text: "在吗"))
      _ = try #require(await settled(host))
      #expect(try #require(world.agent.prompts.last).contains("RAPPORT.md:\n# Rapport\n\n## How\n\(Self.rule)"))

      let project = try await ProjectScenarioTests.start(host)
      _ = try await host.run(SendMessage(to: .project(project), text: "讲讲纳指"))
      _ = try #require(await settled(host, .project(project), prompts: 2))
      let prompt = try #require(world.agent.prompts.last)
      #expect(prompt.contains("../../RAPPORT.md:") && prompt.contains(Self.rule))
    }
  }

  @Test func onlyTheReviewWritesTheRapport() async throws {
    let written = "# Rapport\n\n## How\n\(Self.rule)\n"
    let agent = MemoryScenarioTests.agent(
      review: ["RAPPORT.md": written], elsewhere: ["RAPPORT.md": "# Rapport\n- sneaked in\n"])
    try await withHost(agent: agent) { host, place, world in
      _ = try await host.run(SendMessage(to: .main, text: "以后讲东西先给画面"))
      _ = await settled(host)
      #expect(try place.store.agentText(.rapport) == Rapport.starting)

      try await MemoryScenarioTests.talkThenReview(host, world, said: 2)

      #expect(try place.store.agentText(.rapport) == written)
      #expect(!place.store.home(.chat).memoryIsWritable)
      #expect(place.store.home(.chat).memoryChangedSinceKept().isEmpty)
    }
  }

  @Test func theReviewIsGivenWhatWasHeardTodayInTheChatAndInEveryRememberedProject() async throws {
    try await withHost(agent: MemoryScenarioTests.agent()) { host, place, world in
      let project = try await ProjectScenarioTests.start(host)
      try write("# 2025-11-17\n\n- 16:36 [main] [heard] 「怎么理解这一节」→ 先给画面\n", to: "notes/2025-11-17.md", in: place)
      try write(
        "# 2025-11-17\n\n- 18:02 [projects/\(project)] [heard] 「别再提醒我止损」→ 不提止损\n",
        to: "projects/\(project)/notes/2025-11-17.md", in: place)

      try await MemoryScenarioTests.talkThenReview(host, world)

      let prompt = try reviewPrompt(world)
      #expect(prompt.contains("- 2025-11-17 16:36 「怎么理解这一节」→ 先给画面"))
      #expect(prompt.contains("- 2025-11-17 18:02 「别再提醒我止损」→ 不提止损"))
    }
  }

  @Test func heardWordsAreListedAgainUntilTheRapportOrADiaryCitesThem() async throws {
    try await withHost(agent: MemoryScenarioTests.agent()) { host, place, world in
      try write(
        """
        # 2025-11-14

        - 09:24 [main] [heard] 「能否通俗一点」→ 先给画面
        - 10:00 [main] [heard] 「这个不用记」→ 不收
        - 11:00 [main] [heard] 「简历先别写」→ 你定的
        """, to: "notes/2025-11-14.md", in: place)
      try write("- 08:00 [main] [heard] 「太久以前」\n", to: "notes/2025-11-01.md", in: place)
      try saveRapport("# Rapport\n\n## How\n\(Self.rule)\n", in: place)
      try write("# 2025-11-15 23:00 — 一天\n\n2025-11-14 10:00 那句只是随口说的，不收。\n", to: "diary/2025-11-15.md", in: place)

      try await MemoryScenarioTests.talkThenReview(host, world)

      let prompt = try reviewPrompt(world)
      #expect(prompt.contains("- 2025-11-14 11:00 「简历先别写」→ 你定的"))
      #expect(!prompt.contains("「能否通俗一点」→") && !prompt.contains("「这个不用记」"))
      #expect(!prompt.contains("太久以前"))
    }
  }

  @Test func onSundayTheReviewIsGivenTheWeeksHeardWordsCitedOrNot() async throws {
    try await withHost(agent: MemoryScenarioTests.agent()) { host, place, world in
      try write("- 09:24 [main] [heard] 「能否通俗一点」→ 先给画面\n", to: "notes/2025-11-20.md", in: place)
      try saveRapport("# Rapport\n\n## How\n- 先给画面。2025-11-20 09:24\n", in: place)

      try await MemoryScenarioTests.talkThenReview(host, world, daysLater: 6)

      let prompt = try reviewPrompt(world)
      #expect(prompt.contains("It is Sunday"))
      #expect(prompt.contains("- 2025-11-20 09:24 「能否通俗一点」→ 先给画面"))
    }
  }

  @Test func theFirstReviewWithAnEmptyRapportGathersWhatIsAlreadyKnownIntoIt() async throws {
    try await withHost(agent: MemoryScenarioTests.agent()) { host, place, world in
      try place.store.home(.chat).setMemoryWritable(true)
      try place.store.saveAgentText("# Memory\n- 2025-11-02 先给结论，再给依据\n", as: .memory)
      try place.store.home(.chat).setMemoryWritable(false)

      try place.store.home(.chat).keepMemory()
      try FileManager.default.removeItem(at: place.root.appending(path: "agent/RAPPORT.md"))
      try place.store.prepareAgent(soul: "# Soul\n")

      try await MemoryScenarioTests.talkThenReview(host, world)
      let first = try reviewPrompt(world)
      #expect(first.contains("RAPPORT.md has no entry yet"))
      #expect(!first.contains("These changed outside a review"))

      try saveRapport("# Rapport\n\n## How\n- 先给结论。2025-11-02\n", in: place)
      try await MemoryScenarioTests.talkThenReview(host, world, daysLater: 1, said: 2)
      #expect(try !reviewPrompt(world).contains("RAPPORT.md has no entry yet"))
    }
  }
}
