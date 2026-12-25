import Foundation
import LociModel
import LociRemote

extension PeerLink {
  /// Pre-opens and authenticates the dedicated `.data` connection in the background once `.control` is ready,
  /// so the first media chunk, cover, or PDF fetch avoids a cold dial and Noise handshake round-trip.
  package func prewarmData() async {
    guard !isStopped, currentControl != nil, data == nil, dialingData == nil else { return }
    _ = await session(for: .data)
  }

  /// Updates this Mac's per-peer custom relay URL and hot-reconnects if currently routed over the old relay.
  func updatePeerRelayURL(_ url: URL?) async {
    let previousEffective = access.effectiveRelay(override: activeRelayURL)
    peerRelayURL = url
    let nextEffective = access.effectiveRelay(override: activeRelayURL)
    guard previousEffective != nextEffective else { return }
    await reconnectRelayIfNeeded()
  }

  /// Updates the client-wide fallback relay URL and hot-reconnects if this peer uses the fallback relay.
  func updateClientRelayURL(_ url: URL?) async {
    let previousEffective = access.effectiveRelay(override: activeRelayURL)
    clientRelayURL = url
    let nextEffective = access.effectiveRelay(override: activeRelayURL)
    guard previousEffective != nextEffective else { return }
    await reconnectRelayIfNeeded()
  }

  /// Updates the underlying default relay access and hot-reconnects if this peer uses the default relay.
  func updateDefaultRelay(_ relay: Relay?) async {
    let previousEffective = access.effectiveRelay(override: activeRelayURL)
    if let relay {
      access.relay = relay
      access.hasDefaultRelay = true
    } else {
      access.hasDefaultRelay = false
    }
    let nextEffective = access.effectiveRelay(override: activeRelayURL)
    guard previousEffective != nextEffective else { return }
    await reconnectRelayIfNeeded()
  }

  private func reconnectRelayIfNeeded() async {
    guard !isStopped else { return }
    if let control {
      guard control.route == .relay else { return }
      retryNow()
      retireData()
      await control.session.retire()
    } else {
      retryNow()
      wakeFromAway()
    }
  }
}
