import Foundation
import LociClient
import LociModel
import LociRemote
import Synchronization

/// A Mac on an in-process relay that welcomes or refuses every handshake. It records who called and what was
/// asked of it. Calls and subscriptions without a supplied value answer with a known failure.
final class FakeMac: Sendable {
  enum Answer: Sendable {
    /// Opens with no secret, invites with `secret`.
    case welcome
    case refuseAsUnknown
    /// Cannot read a phone's hello, as a Loci from before phones: closes as a protocol error, unanswered.
    case closeAsAnOlderMac
  }

  static let served = HostError.storage("served by the fake Mac")

  let key: DeviceKey
  let machine: Machine
  let secret = Data(repeating: 7, count: 32)
  private let record = Record()
  private let serving: Task<Void, Never>

  /// `capabilities` is what the Mac says it understands; `nil` is a Mac from before the exchange.
  init(
    _ name: String, on relay: LoopbackRelay, answer: Answer,
    capabilities: WireCapabilities? = Wire.capabilities, feed: @escaping @Sendable (String) -> Data? = { _ in nil }
  ) async throws {
    let key = try DeviceKey()
    self.key = key
    let machine = Machine(id: key.machineID, name: name, model: .studio)
    self.machine = machine
    let secret = secret
    let record = record
    let decide: @Sendable (Hello) -> Decision = { hello in
      record.callers.withLock { $0.append(hello.caller) }
      switch (answer, hello.purpose) {
      case (.refuseAsUnknown, _), (.closeAsAnOlderMac, _): return .refuse(.unknown)
      case (.welcome, .invite): return .welcome(machine, preSharedKey: secret)
      case (.welcome, _): return .welcome(machine, preSharedKey: nil)
      }
    }
    let events = RelayAgent(relay: relay.relay, token: key.routeToken, dialer: relay).run()
    serving = Task {
      for await event in events {
        guard case .connection(let socket) = event else { continue }
        Task {
          if case .closeAsAnOlderMac = answer {
            _ = try? await socket.receive()
            return await socket.close(code: 1002)
          }
          guard
            let answered = try? await Greeting.answer(
              socket, as: key, capabilities: capabilities, decide: decide)
          else { return }
          switch answered.purpose {
          case .invite:
            if let verdict = (try? await answered.channel.receive()).flatMap(PairingVerdict.init) {
              record.verdicts.withLock { $0.append(verdict) }
            }
          case .open:
            await Self.serve(answered.channel, record: record, feed: feed)
          case .pair:
            await answered.channel.close()
          }
        }
      }
    }
    await relay.registration(of: key.routeToken)
  }

  deinit {
    serving.cancel()
  }

  private static func serve(_ channel: SecureChannel, record: Record, feed: @Sendable (String) -> Data?) async {
    while let message = try? await channel.receive() {
      switch Frame(message) {
      case .call(let id, let name, _):
        record.requests.withLock { $0.append(name) }
        try? await channel.send(Frame.failure(id: id, served).encoded)
      case .subscribe(let id, let name, _):
        record.requests.withLock { $0.append(name) }
        let answer = feed(name).map { Frame.feed(id: id, body: $0) } ?? .failure(id: id, served)
        try? await channel.send(answer.encoded)
      default:
        continue
      }
    }
  }

  var receivedVerdicts: [PairingVerdict] { record.verdicts.withLock { $0 } }
  var callers: [Caller] { record.callers.withLock { $0 } }
  /// The names of the commands and subscriptions that reached this Mac.
  var requests: [String] { record.requests.withLock { $0 } }

  func invite(id: EntityID, expires: Timestamp) -> Invite? {
    Invite(id: id, name: machine.name, model: machine.model, address: key.address, secret: secret, expires: expires)
  }

  var peer: PairedPeer {
    PairedPeer(machine: machine, address: key.address, pairedAt: Timestamp(millisecondsSince1970: 0))
  }
}

final class Record: Sendable {
  let verdicts = Mutex<[PairingVerdict]>([])
  let callers = Mutex<[Caller]>([])
  let requests = Mutex<[String]>([])
}

/// A phone's client side, on the same in-process relay, with a folder of its own.
struct Client {
  let paired: PairedMacs
  let folder: MachineFolder
  let me: Phone

  static let now = Timestamp(millisecondsSince1970: 1_763_337_600_000)

  init(
    on relay: LoopbackRelay, folder: MachineFolder, clock: any Clock<Duration> = ContinuousClock(),
    heartbeat: Heartbeat = Heartbeat(interval: .milliseconds(50), missesAllowed: 3, dialTimeout: .milliseconds(300)),
    backoff: Backoff = Backoff(first: .milliseconds(10), longest: .milliseconds(50))
  ) throws {
    let key = try DeviceKey()
    me = Phone(id: PhoneID(publicKey: key.publicKey), name: "iPhone")
    self.folder = folder
    paired = PairedMacs(
      as: .phone(me), key: key,
      access: RelayAccess(
        relay: relay.relay, dialer: relay, heartbeat: heartbeat, backoff: backoff, clock: clock,
        random: { 0 }),
      folder: folder, now: { Self.now })
  }

  static func withFolder(_ body: (MachineFolder) async throws -> Void) async throws {
    let root = FileManager.default.temporaryDirectory.appending(path: "loci-client-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: root) }
    try await body(MachineFolder(root: root))
  }
}

/// Waits up to two seconds for `condition`.
func until(_ condition: () async -> Bool) async -> Bool {
  for _ in 0..<400 {
    if await condition() { return true }
    try? await Task.sleep(for: .milliseconds(5))
  }
  return false
}
