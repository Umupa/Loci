import Foundation
import LociClient
import LociModel
import Synchronization
import Testing

/// IP-S62: what was chosen on a notification reaches the Mac, at once or when the app next does.
struct NextUpActionTests {
  static let studio = MachineID(publicKey: Data(repeating: 1, count: 32))

  static func action(_ choice: NextUpAction.Choice, version: Int = 2) -> NextUpAction {
    NextUpAction(
      id: EntityID(), machine: studio, card: EntityID(), version: version, choice: choice,
      at: Timestamp(millisecondsSince1970: 0))
  }

  /// Answers from a script and records the commands it was sent by name.
  final class DeckHost: LociModel.Host {
    let answers: Mutex<[HostError?]>
    let sent = Mutex<[String]>([])
    let later = Mutex<[SetNextUp.Choice]>([])

    init(_ answers: [HostError?] = []) {
      self.answers = Mutex(answers)
    }

    func run<C: Command>(_ command: C) async throws(HostError) -> C.Reply {
      let answer = answers.withLock { $0.isEmpty ? nil : $0.removeFirst() }
      if let answer { throw answer }
      sent.withLock { $0.append(C.name) }
      if let set = command as? SetNextUp { later.withLock { $0.append(set.choice) } }
      guard let done = Done() as? C.Reply else { throw .invalidRequest("no reply") }
      return done
    }

    func subscribe<S: Subscription>(_ subscription: S) -> AsyncStream<Feed<S.Value>> { AsyncStream { $0.finish() } }
    func upload(_ file: LocalFile) async throws(HostError) -> Upload { throw .offline }
    func upload(_ bytes: Data, named name: String) async throws(HostError) -> Upload { throw .offline }
    func localFile(_ place: LocalPlace) async -> LocalFile? { nil }
    func modelSettingsAccess() async -> (any ModelSettingsAccess)? { nil }
  }

  @Test func eachChoiceIsTheDecksOwnCommand() async throws {
    try await Client.withFolder { folder in
      for choice in [NextUpAction.Choice.start, .later, .decline] { try folder.queue(Self.action(choice)) }
      let host = DeckHost()

      await ActionSender.send(from: folder, on: Self.studio, to: host)

      #expect(host.sent.withLock { $0 } == [StartNextUp.name, SetNextUp.name, SetNextUp.name])
      #expect(host.later.withLock { $0 } == [.later(.after(minutes: 60)), .decline])
      #expect(folder.actions().isEmpty)
    }
  }

  @Test func whileTheMacIsOfflineTheChoicesWait() async throws {
    try await Client.withFolder { folder in
      try folder.queue(Self.action(.decline))
      await ActionSender.send(from: folder, on: Self.studio, to: DeckHost([.offline]))
      #expect(folder.actions().count == 1)
      #expect(MachineFolder(root: folder.root).actions().count == 1)
    }
  }

  @Test func aChoiceOnACardThatChangedIsLetGo() async throws {
    try await Client.withFolder { folder in
      try folder.queue(Self.action(.decline, version: 1))
      await ActionSender.send(from: folder, on: Self.studio, to: DeckHost([.invalidRequest("version 1 is old")]))
      #expect(folder.actions().isEmpty)
    }
  }

  @Test func thePhonesTokenIsKeptForTheAppToRegister() throws {
    try MachineFolderTests.withFolder { folder in
      #expect(folder.pushRegistration() == nil)
      let registration = PushRegistration(token: Data([1]), environment: .sandbox, topic: "com.loci.mobile.dev")
      try folder.keepPushRegistration(registration)
      try folder.keepActivityToken(ActivityToken(.reply, token: Data([2])))
      try folder.keepActivityToken(ActivityToken(.reply, token: Data([3])))

      #expect(
        MachineFolder(root: folder.root).pushRegistration()?.activities == [ActivityToken(.reply, token: Data([3]))])
    }
  }

  @Test func aMacThatDoesNotKnowPushesIsNotAskedToRegister() async throws {
    let withoutPush = WireCapabilities(
      protocolVersion: Wire.protocolVersion, commands: Wire.capabilities.commands.subtracting([RegisterPush.name]),
      subscriptions: Wire.capabilities.subscriptions)
    try await CapabilityTests.connected(to: withoutPush) { host, studio in
      let registration = PushRegistration(token: Data([1]), environment: .sandbox, topic: "com.loci.mobile.dev")
      await #expect(throws: HostError.olderMac) { _ = try await host.run(RegisterPush(registration)) }
      #expect(studio.requests.isEmpty)
    }
  }
}
