import Foundation
import LociModel
import LociStore
import Testing

@testable import LociHost

/// PJ-S19–PJ-S23: the main conversation starts a project and hands it what it needs, looks into a remembered
/// project when asked, and leaves the rest of a project to the project. The companion runs on Codex.
@Suite(.timeLimit(.minutes(1)))
struct ProjectHandoverTests {
  static let handover = "你说过每周看一次纳指和那三只基金：易方达蓝筹、广发纳指、招商白酒。"

  static var agent: FakeAgent { FakeAgent(provider: .codex) }

  /// Hands a project over from the main conversation and waits for the companion there to answer.
  static func handOver(_ host: LocalHost, icon: String? = "chart.pie") async throws -> Project {
    let reply = await Background.call(
      HandOverProject("投资", icon: icon, handover: handover), from: .conversation(.main), on: host)
    guard case .value(let data)? = reply else { throw HostError.invalidRequest("\(String(describing: reply))") }
    let project = try JSONDecoder().decode(Project.self, from: data)
    _ = try #require(
      await value(host.subscribe(OneConversation(.project(project.id)))) { conversation in
        conversation.turn == nil && conversation.bodies.contains { if case .reply = $0 { true } else { false } }
      })
    return project
  }

  @Test func theChatStartsANamedProjectThatOpensWithTheHandoverAndSetsItselfUp() async throws {
    try await withHost(agent: Self.agent) { host, place, world in
      let project = try await Self.handOver(host)

      #expect(project.name == "投资" && project.symbol == "chart.pie")
      #expect(world.agent.opened.last?.workingDirectory == place.store.home(.project(project.id)).folder)
      let prompt = try #require(world.agent.prompts.last)
      #expect(prompt.typed.hasPrefix("You started this project") && prompt.typed.hasSuffix(Self.handover))
      let conversation = try await host.conversation(.project(project.id))
      #expect(conversation.bodies.first == .prompt(Prompt(text: Self.handover, purpose: .handover)))
      #expect(conversation.messages.filter(\.isTyped).isEmpty)
      let bar = try #require(await ProjectScenarioTests.bar(host) { $0.projects.map(\.name) == ["投资"] })
      #expect(bar.unseen == [project.id])
    }
  }

  @Test func onlyTheMainConversationStartsAProject() async throws {
    try await withHost(agent: Self.agent) { host, _, _ in
      let project = try await Self.handOver(host).id
      let command = HandOverProject("旅行", handover: "下个月去东京。")

      let fromProject = await Background.call(command, from: .conversation(.project(project)), on: host)
      let fromItem = await Background.call(command, from: .conversation(.item(EntityID())), on: host)

      #expect(fromProject == .failed(.invalidRequest(HandOverProject.outside)))
      #expect(fromItem == .failed(.invalidRequest(HandOverProject.outside)))
      #expect(host.store.projects().map(\.id) == [project])
    }
  }

  @Test func aHandoverNeedsWordsAndAKnownIcon() async throws {
    try await withHost(agent: Self.agent) { host, _, _ in
      for command in [
        HandOverProject("投资", handover: "  "), HandOverProject(" ", handover: Self.handover),
        HandOverProject("投资", icon: "not.a.symbol", handover: Self.handover),
      ] {
        let reply = await Background.call(command, from: .conversation(.main), on: host)
        guard case .failed(.invalidRequest)? = reply else {
          Issue.record("\(String(describing: reply))")
          continue
        }
      }
      #expect(host.store.projects().isEmpty)
    }
  }

  @Test func theChatFindsWhatWasSaidInARememberedProjectWhenItNamesIt() async throws {
    try await withHost(agent: Self.agent) { host, _, _ in
      let project = try await Self.handOver(host).id
      _ = try await host.run(SendMessage(to: .project(project), text: "酒店订在浅草的蓝玻璃旅馆"))
      _ = try #require(await settled(host, .project(project)))

      let named = await Background.call(Recall("蓝玻璃旅馆", in: project), from: .conversation(.main), on: host)
      let unnamed = await Background.call(Recall("蓝玻璃旅馆"), from: .conversation(.main), on: host)

      let hits = try ProjectScenarioTests.hits(named)
      #expect(!hits.isEmpty && hits.allSatisfy { $0.path.hasPrefix("projects/\(project)/") })
      #expect(try ProjectScenarioTests.hits(unnamed).isEmpty)
    }
  }

  @Test func onlyTheMainConversationLooksIntoAProjectAndNeverOneKeptOutOfMemory() async throws {
    try await withHost(agent: Self.agent) { host, _, _ in
      let project = try await Self.handOver(host).id
      let recall = Recall("基金", in: project)

      let fromProject = await Background.call(recall, from: .conversation(.project(project)), on: host)
      _ = try await host.run(SetProjectRemembered(project, remembered: false))
      let keptOut = await Background.call(recall, from: .conversation(.main), on: host)

      #expect(fromProject == .failed(.invalidRequest(ToolGateway.chatOnly)))
      guard case .failed(.invalidRequest)? = keptOut else {
        Issue.record("\(String(describing: keptOut))")
        return
      }
    }
  }

  @Test func theChatIsToldHowToStartAndLookIntoProjectsAndAProjectIsNot() async throws {
    try await withHost(agent: Self.agent) { host, place, _ in
      let project = try await Self.handOver(host).id
      _ = try await host.run(SendMessage(to: .main, text: "投资项目最近怎样"))
      _ = try #require(await settled(host))

      #expect(place.store.home(.chat).instructions().contains("# Projects"))
      #expect(!place.store.home(.project(project)).instructions().contains("# Projects"))
    }
  }
}
