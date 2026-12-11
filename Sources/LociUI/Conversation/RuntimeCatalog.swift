import LociModel
import SwiftUI

/// Per-provider observable model list slot so updating one provider only notifies views using that provider.
@MainActor
@Observable
final class ProviderModelSlot {
  var models: [AgentModel]?
}

/// Window-level cache of installed agent CLIs and per-provider model lists so opening new project pages never
/// re-runs `DetectAgents()` on mount or opens duplicate `AgentModelList` subscriptions per conversation.
@MainActor
@Observable
final class RuntimeCatalog {
  private(set) var installations: [AgentInstallation] = []
  @ObservationIgnored private var loaded = false
  @ObservationIgnored private let modelSlots: [Provider: ProviderModelSlot]
  @ObservationIgnored private var modelTasks: [Provider: Task<Void, Never>] = [:]

  init() {
    modelSlots = Dictionary(uniqueKeysWithValues: Provider.allCases.map { ($0, ProviderModelSlot()) })
  }

  func load(from host: any LociModel.Host) async {
    guard !loaded else { return }
    do {
      installations = try await host.run(DetectAgents())
      loaded = true
    } catch {
      return
    }
  }

  func models(for provider: Provider) -> [AgentModel]? {
    modelSlots[provider]?.models
  }

  func ensureModels(for provider: Provider, from host: any LociModel.Host) {
    guard modelTasks[provider] == nil, let slot = modelSlots[provider] else { return }
    modelTasks[provider] = Task {
      for await feed in host.subscribe(AgentModelList(provider)) {
        if Task.isCancelled { break }
        if slot.models != feed.value { slot.models = feed.value }
      }
    }
  }

  func stop() {
    for task in modelTasks.values { task.cancel() }
    modelTasks.removeAll()
  }

  func reset() {
    stop()
    loaded = false
    installations = []
    for slot in modelSlots.values { slot.models = nil }
  }
}

/// Non-observed frame store for placing a conversation's runtime island against its composer and trigger,
/// waking the island host only while the island is open.
@MainActor
final class RuntimeIslandFrames {
  nonisolated static let space = "runtimeIsland"
  private(set) var composer: CGRect?
  private(set) var trigger: CGRect?
  var onUpdate: (() -> Void)?

  func setComposer(_ frame: CGRect) {
    guard composer != frame else { return }
    composer = frame
    onUpdate?()
  }

  func setTrigger(_ frame: CGRect) {
    guard trigger != frame else { return }
    trigger = frame
    onUpdate?()
  }
}

/// Bridge from `ConversationView`'s outer `LatestButton` to the inner `ScrollViewReader`.
@MainActor
final class ConversationScrollAction {
  var jump: (() -> Void)?
}

/// Draws the composer's glass capsule stably across page slides so Core Animation moves the hosted page layer
/// without tearing down and recreating its visual-effect backdrop on every turn.
struct ComposerBackdrop<S: InsettableShape>: View {
  let shape: S

  var body: some View {
    ZStack {
      shape.fill(.ultraThinMaterial)
      shape.fill(Palette.composerGlass)
    }
    .shadow(color: .black.opacity(0.18), radius: 15, y: 8)
  }
}

extension EnvironmentValues {
  /// Cached agent installations shared across all conversations in a window.
  @Entry var runtimeCatalog: RuntimeCatalog?
  /// Non-observed composer and trigger frames for the enclosing conversation's runtime island.
  @Entry var runtimeIslandFrames: RuntimeIslandFrames?
}
