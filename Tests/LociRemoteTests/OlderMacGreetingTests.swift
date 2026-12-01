import Foundation
import LociModel
import Testing

@testable import LociRemote

/// IP-S18: a Mac whose Loci predates phones cannot read a phone's hello, and the phone can tell, through a
/// relay that turns the Mac's protocol error into a normal close.
struct OlderMacGreetingTests {
  typealias Mac = GreetingTests.Mac
  typealias Handset = PhoneGreetingTests.Handset

  /// The hello as every Loci before phones read it: a Mac and its address, nothing else.
  struct MacOnlyHello: Decodable {
    let from: Machine
    let address: PeerAddress
    let purpose: Purpose
  }

  /// Answers as `Greeting.answer` did before phones (7c3cf216): a hello it cannot decode ends the handshake
  /// with close code 1002 and no answer.
  static func answerAsAnOlderMac(_ socket: any MessageSocket, as key: DeviceKey) async {
    do {
      guard case .binary(let first) = try await socket.receive(), let marker = first.first,
        let pattern = HandshakePattern(marker: marker)
      else { throw GreetingError.channel(.malformed) }
      var handshake = Handshake(pattern, role: .responder, prologue: Greeting.prologue, localStatic: key.privateKey)
      _ = try JSONDecoder().decode(MacOnlyHello.self, from: handshake.read(first.dropFirst()))
    } catch {
      await socket.close(code: 1002)
    }
  }

  @Test func aPhoneThatAnOlderMacCannotReadIsToldSo() async throws {
    let relay = LoopbackRelay()
    let studio = try Mac("Mac Studio")
    let iPhone = try Handset("iPhone")
    let (client, served, agent) = try await GreetingTests.connect(relay, to: studio)
    defer { withExtendedLifetime(agent) {} }

    async let answered: Void = Self.answerAsAnOlderMac(served, as: studio.key)
    await #expect(throws: GreetingError.notUnderstood) {
      _ = try await Greeting.dial(
        client, as: iPhone.key, phone: iPhone.phone, to: studio.key.address, purpose: .invite(EntityID()),
        preSharedKey: Data(repeating: 7, count: 32))
    }
    await answered
  }

  @Test func aMacThatHangsUpOnPurposeIsNotCalledOlder() async throws {
    let relay = LoopbackRelay()
    let studio = try Mac("Mac Studio")
    let iPhone = try Handset("iPhone")
    let (client, served, agent) = try await GreetingTests.connect(relay, to: studio)
    defer { withExtendedLifetime(agent) {} }

    async let answered = Greeting.answer(served, as: studio.key) { _ in .drop }
    await #expect(throws: GreetingError.channel(.socket(.closed(code: Greeting.hungUp)))) {
      _ = try await Greeting.dial(
        client, as: iPhone.key, phone: iPhone.phone, to: studio.key.address, purpose: .open(.control))
    }
    #expect(try await answered == nil)
  }

  @Test func aCurrentMacRefusingAnExpiredInviteIsARefusal() async throws {
    let relay = LoopbackRelay()
    let studio = try Mac("Mac Studio")
    let iPhone = try Handset("iPhone")
    let (client, served, agent) = try await GreetingTests.connect(relay, to: studio)
    defer { withExtendedLifetime(agent) {} }

    async let answered = Greeting.answer(served, as: studio.key) { _ in .refuse(.inviteExpired) }
    await #expect(throws: GreetingError.refused(.inviteExpired)) {
      _ = try await Greeting.dial(
        client, as: iPhone.key, phone: iPhone.phone, to: studio.key.address, purpose: .invite(EntityID()),
        preSharedKey: Data(repeating: 7, count: 32))
    }
    #expect(try await answered == nil)
  }
}
