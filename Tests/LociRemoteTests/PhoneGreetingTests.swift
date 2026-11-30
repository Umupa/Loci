import Foundation
import LociModel
import Testing

@testable import LociRemote

/// R-S13, R-S15: a phone greets a Mac, and both ends say what they understand.
struct PhoneGreetingTests {
  typealias Mac = GreetingTests.Mac

  struct Handset {
    let key: DeviceKey
    let phone: Phone

    init(_ name: String) throws {
      key = try DeviceKey()
      phone = Phone(id: PhoneID(publicKey: key.publicKey), name: name)
    }
  }

  @Test func aPhoneGreetsAMacAndIsKnownAsAPhone() async throws {
    let relay = LoopbackRelay()
    let studio = try Mac("Mac Studio")
    let iPhone = try Handset("iPhone")
    let (client, served, agent) = try await GreetingTests.connect(relay, to: studio)
    defer { withExtendedLifetime(agent) {} }

    async let answered = Greeting.answer(served, as: studio.key) { _ in .welcome(studio.machine, preSharedKey: nil) }
    let dialed = try await Greeting.dial(
      client, as: iPhone.key, phone: iPhone.phone, to: studio.key.address, purpose: .open(.control))
    let greeted = try #require(try await answered)

    #expect(dialed.peer == studio.machine)
    #expect(greeted.caller == .phone(iPhone.phone, publicKey: iPhone.key.publicKey))
    #expect(greeted.caller.id == .phone(iPhone.phone.id))
    try await dialed.channel.send(Data("hi".utf8))
    #expect(try await greeted.channel.receive() == Data("hi".utf8))
  }

  @Test func aPhoneNamingAnotherKeysIdIsNotTrusted() async throws {
    let relay = LoopbackRelay()
    let studio = try Mac("Mac Studio")
    let iPhone = try Handset("iPhone")
    let other = try Handset("Other")
    let (client, served, agent) = try await GreetingTests.connect(relay, to: studio)
    defer { withExtendedLifetime(agent) {} }

    let answering = Task { () async -> GreetingError? in
      do throws(GreetingError) {
        _ = try await Greeting.answer(served, as: studio.key) { _ in .welcome(studio.machine, preSharedKey: nil) }
        return nil
      } catch {
        return error
      }
    }

    await #expect(throws: GreetingError.self) {
      _ = try await Greeting.dial(
        client, as: iPhone.key, phone: other.phone, to: studio.key.address, purpose: .open(.control))
    }
    #expect(await answering.value == .impostor)
  }

  @Test func bothEndsLearnWhatTheOtherUnderstands() async throws {
    let relay = LoopbackRelay()
    let studio = try Mac("Mac Studio")
    let iPhone = try Handset("iPhone")
    let (client, served, agent) = try await GreetingTests.connect(relay, to: studio)
    defer { withExtendedLifetime(agent) {} }
    let phoneKnows = WireCapabilities(protocolVersion: 1, commands: ["item.list"], subscriptions: [])

    async let answered = Greeting.answer(served, as: studio.key) { _ in .welcome(studio.machine, preSharedKey: nil) }
    let dialed = try await Greeting.dial(
      client, as: iPhone.key, phone: iPhone.phone, to: studio.key.address, purpose: .open(.control),
      capabilities: phoneKnows)
    let greeted = try #require(try await answered)

    #expect(dialed.peerCapabilities == Wire.capabilities)
    #expect(greeted.callerCapabilities == phoneKnows)
  }

  @Test func aMacOlderThanTheExchangeIsKnownByItsSilence() async throws {
    let relay = LoopbackRelay()
    let studio = try Mac("Mac Studio")
    let laptop = try Mac("MacBook")
    let (client, served, agent) = try await GreetingTests.connect(relay, to: studio)
    defer { withExtendedLifetime(agent) {} }

    async let answered = Greeting.answer(served, as: studio.key, capabilities: nil) { _ in
      .welcome(studio.machine, preSharedKey: nil)
    }
    let dialed = try await Greeting.dial(
      client, as: laptop.key, me: laptop.machine, to: studio.key.address, purpose: .open(.control), capabilities: nil)
    let greeted = try #require(try await answered)

    #expect(dialed.peerCapabilities == nil)
    #expect(greeted.callerCapabilities == nil)
  }

  /// What every Loci before the exchange of capabilities wrote and read.
  struct OldHello: Codable, Equatable {
    let from: Machine
    let address: PeerAddress
    let purpose: Purpose
  }

  enum OldAnswer: Codable, Equatable {
    case welcome(Machine)
    case refused(Refusal)
  }

  @Test func aMacsHelloAndAnswerStayReadableByOlderMacsAndBack() throws {
    let laptop = try Mac("MacBook")
    let hello = Hello(
      caller: .mac(laptop.machine, laptop.key.address), purpose: .open(.data), capabilities: Wire.capabilities)
    let old = OldHello(from: laptop.machine, address: laptop.key.address, purpose: .open(.data))

    #expect(try JSONDecoder().decode(OldHello.self, from: JSONEncoder().encode(hello)) == old)
    let fromOld = try JSONDecoder().decode(Hello.self, from: JSONEncoder().encode(old))
    #expect(fromOld == Hello(caller: hello.caller, purpose: hello.purpose, capabilities: nil))

    let answer = Answer.welcome(laptop.machine, Wire.capabilities)
    #expect(try JSONDecoder().decode(OldAnswer.self, from: JSONEncoder().encode(answer)) == .welcome(laptop.machine))
    let oldAnswer = try JSONEncoder().encode(OldAnswer.welcome(laptop.machine))
    #expect(try JSONDecoder().decode(Answer.self, from: oldAnswer) == .welcome(laptop.machine, nil))
  }

  @Test func theCapabilitiesNameEveryCommandAndSubscriptionAnotherDeviceMayUse() {
    #expect(Wire.capabilities.knows(command: SendMessage.name))
    #expect(Wire.capabilities.knows(subscription: OneConversation.name))
    #expect(!Wire.capabilities.knows(command: "note.someday"))
    #expect(Wire.capabilities.commands.count == Wire.commands.count)
  }
}
