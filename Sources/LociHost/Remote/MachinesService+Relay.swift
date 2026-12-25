import Foundation
import LociClient
import LociModel
import LociRemote
import LociStore

extension MachinesService {
  /// The relay this Mac currently registers with: the configured self-hosted relay (using only its own optional key,
  /// never the default relay's key), `defaultRelay` when `customRelayURL` is `nil`, or `nil` when neither exists.
  var effectiveRelay: Relay? {
    if let customRelayURL {
      return Relay(address: customRelayURL, registrationKey: customRelayKey)
    }
    return defaultRelay
  }

  func syncAvailability() {
    let next: RemoteAvailability = effectiveRelay != nil ? .available : .missingRelay
    if availabilityBox.set(next) {
      publishRoster()
    }
  }

  func makeAgent(for relay: Relay) -> RelayAgent {
    RelayAgent(
      relay: relay, token: key.routeToken, dialer: access.dialer, heartbeat: access.heartbeat,
      backoff: access.backoff, clock: access.clock, random: access.random)
  }

  func startAgentLoop() {
    agentTask?.cancel()
    agentTask = nil
    guard let currentAgent = agent else { return }
    agentTask = Task { [weak self] in
      for await event in currentAgent.run() {
        guard !Task.isCancelled else { return }
        await self?.handle(event)
      }
    }
  }

  public func relaySettings() async -> RelaySettings {
    if let settings = try? await local.run(ReadRelaySettings()), settings.url != nil || customRelayURL == nil {
      return settings
    }
    return await relayCoordinator.currentSettings(fallbackURL: customRelayURL)
  }

  @discardableResult
  public func setRelaySettings(_ settings: SetRelaySettings) async throws(HostError) -> RelaySettings {
    do throws(HostError) {
      let saved = try await local.run(settings)
      let current = await relayCoordinator.currentConfig()
      if current.url != saved.url {
        let updated = try await relayCoordinator.apply(settings)
        await applyRelayConfig(updated)
      } else {
        await applyRelayConfig(current)
      }
      return saved
    } catch .olderMac, .offline {
      let updated = try await relayCoordinator.apply(settings, fallbackURL: customRelayURL)
      await applyRelayConfig(updated)
      return updated.settings
    }
  }

  public func relayURL(for machine: MachineID) async -> URL? {
    await paired.relayURL(for: machine)
  }

  @discardableResult
  public func setRelayURL(_ url: String?, for machine: MachineID) async throws(HostError) -> URL? {
    try await paired.setRelayURL(url, for: machine)
  }

  public func clientRelayURL() async -> URL? {
    await paired.clientRelayURL()
  }

  @discardableResult
  public func setClientRelayURL(_ url: String?) async throws(HostError) -> URL? {
    try await paired.setClientRelayURL(url)
  }

  /// Hot-switches `RelayAgent` and `PairedMacs` to the updated self-hosted relay configuration, stopping relay
  /// registration cleanly when cleared on a build without a built-in relay.
  func applyRelayConfig(_ config: StoredRelayConfig) async {
    let nextURL = config.url
    let nextKey = nextURL == nil ? nil : config.registrationKey
    guard nextURL != customRelayURL || nextKey != customRelayKey else {
      syncAvailability()
      return
    }
    customRelayURL = nextURL
    customRelayKey = nextKey
    syncAvailability()
    publishRelayAddresses()
    invites = IssuedInvites()
    onRelay = false
    agentTask?.cancel()
    agentTask = nil
    if let target = effectiveRelay {
      agent = makeAgent(for: target)
      if isRunning {
        startAgentLoop()
      }
      await paired.setDefaultRelay(Relay(address: target.address, registrationKey: nil))
    } else {
      agent = nil
      await paired.setDefaultRelay(nil)
    }
  }

  nonisolated func activeRelayAddresses() -> AsyncStream<[String]> {
    let (stream, continuation) = AsyncStream.makeStream(
      of: [String].self, bufferingPolicy: .bufferingNewest(1))
    Task { await self.watchRelayAddresses(continuation) }
    return stream
  }

  private var currentRelayAddressList: [String] {
    customRelayURL.map { [$0.absoluteString] } ?? []
  }

  private func publishRelayAddresses() {
    let list = currentRelayAddressList
    for watcher in relayAddressWatchers.values {
      watcher.yield(list)
    }
  }

  private func watchRelayAddresses(_ continuation: AsyncStream<[String]>.Continuation) {
    let id = allocateWatcher()
    relayAddressWatchers[id] = continuation
    continuation.yield(currentRelayAddressList)
    continuation.onTermination = { _ in Task { await self.dropRelayAddressWatcher(id) } }
  }

  private func dropRelayAddressWatcher(_ id: Int) {
    relayAddressWatchers[id] = nil
  }
}
