import Foundation
import LociModel
import Testing

@testable import LociRemote

/// IP-S66: a push is sealed between one Mac and one phone; the relay and Apple carry it without reading it.
struct SealedPushTests {
  static let now = Timestamp(millisecondsSince1970: 1_800_000_000_000)

  static func message(_ body: String = "E2B 回信想约周四下午聊") -> PushMessage {
    PushMessage(
      id: EntityID(), kind: .card(EntityID(), version: 3, home: .chat, deadline: nil), title: "求职", body: body,
      sentAt: now,
      expires: Timestamp(millisecondsSince1970: now.millisecondsSince1970 + 3_600_000))
  }

  struct Pair {
    let mac: DeviceKey
    let phone: DeviceKey

    init() throws {
      mac = try DeviceKey()
      phone = try DeviceKey()
    }

    var macSide: PushKey { get throws { try PushKey(mac: mac, phone: phone.publicKey) } }
    var phoneSide: PushKey { get throws { try PushKey(phone: phone, mac: mac.publicKey) } }
  }

  @Test func whatTheMacSealsThePhoneOpens() throws {
    let pair = try Pair()
    let message = Self.message()

    #expect(try pair.phoneSide.open(pair.macSide.seal(message)) == message)
  }

  @Test func aCardsDeadlineTravelsSealed() throws {
    let pair = try Pair()
    let deadline = Timestamp(millisecondsSince1970: Self.now.millisecondsSince1970 + 7_200_000)
    let message = PushMessage(
      id: EntityID(), kind: .card(EntityID(), version: 3, home: .chat, deadline: deadline), title: "求职", body: "回信",
      sentAt: Self.now, expires: Timestamp(millisecondsSince1970: Self.now.millisecondsSince1970 + 3_600_000))

    #expect(try pair.phoneSide.open(pair.macSide.seal(message)).kind == message.kind)
  }

  /// A card from a Mac that does not send deadlines, and a phone that does not read them.
  enum EarlierKind: Codable, Equatable {
    case card(EntityID, version: Int, home: Home)
    case reply(ConversationRef)
    case withdraw(EntityID)
  }

  @Test func aCardWithoutADeadlineFromAnEarlierMacIsRead() throws {
    let id = EntityID()
    let earlier = try JSONEncoder().encode(EarlierKind.card(id, version: 3, home: .chat))

    #expect(
      try JSONDecoder().decode(PushMessage.Kind.self, from: earlier)
        == .card(id, version: 3, home: .chat, deadline: nil))
  }

  @Test func anEarlierPhoneReadsACardWithADeadline() throws {
    let id = EntityID()
    let later = try JSONEncoder().encode(
      PushMessage.Kind.card(id, version: 3, home: .chat, deadline: Timestamp(millisecondsSince1970: 1)))

    #expect(try JSONDecoder().decode(EarlierKind.self, from: later) == .card(id, version: 3, home: .chat))
  }

  @Test func theSealedPushShowsNoneOfItsWords() throws {
    let pair = try Pair()
    let message = Self.message()
    let sealed = try pair.macSide.seal(message)
    let envelope = PushEnvelope.alert(sealed, category: "loci.card", thread: MachineID(publicKey: pair.mac.publicKey))

    for secret in [Data(message.title.utf8), Data(message.body.utf8), Data("E2B".utf8)] {
      #expect(sealed.firstRange(of: secret) == nil)
      #expect(envelope.payload.firstRange(of: secret) == nil)
    }
  }

  @Test func anotherPhoneCannotOpenIt() throws {
    let pair = try Pair()
    let stranger = try PushKey(phone: try DeviceKey(), mac: pair.mac.publicKey)

    #expect(throws: PushError.unreadable) { try stranger.open(try pair.macSide.seal(Self.message())) }
  }

  @Test func anotherMacsPushCannotBePassedOffAsThisOnes() throws {
    let pair = try Pair()
    let other = try PushKey(mac: try DeviceKey(), phone: pair.phone.publicKey)

    #expect(throws: PushError.unreadable) { try pair.phoneSide.open(try other.seal(Self.message())) }
  }

  @Test func aChangedByteIsRefused() throws {
    let pair = try Pair()
    var sealed = try pair.macSide.seal(Self.message())
    sealed[sealed.count - 20] ^= 0x01

    #expect(throws: PushError.unreadable) { try pair.phoneSide.open(sealed) }
  }

  @Test func anUnknownVersionIsRefused() throws {
    let pair = try Pair()
    var sealed = try pair.macSide.seal(Self.message())
    sealed[0] = 9

    #expect(throws: PushError.unknownVersion) { try pair.phoneSide.open(sealed) }
  }

  @Test func theAlertOnlyCarriesWordsThePhoneLooksUp() throws {
    let envelope = PushEnvelope.alert(
      Data([1, 2, 3]), category: "loci.card", thread: MachineID(publicKey: Data(count: 32)))
    let json = try #require(try JSONSerialization.jsonObject(with: envelope.payload) as? [String: Any])
    let aps = try #require(json["aps"] as? [String: Any])
    let alert = try #require(aps["alert"] as? [String: String])

    #expect(alert == ["title-loc-key": "push.title", "loc-key": "push.placeholder"])
    #expect(aps["mutable-content"] as? Int == 1)
    #expect(json["l"] as? String == Data([1, 2, 3]).base64EncodedString())
  }

  @Test func theLoopbackRelayRecordsWhatItWouldSendAndSaysWhenATokenIsGone() async throws {
    let relay = LoopbackRelay()
    let target = PushTarget(token: Data([7]), environment: .sandbox, topic: "com.loci.mobile.dev")
    let envelope = PushEnvelope.alert(Data([1]), category: "loci.card", thread: MachineID(publicKey: Data(count: 32)))

    #expect(await relay.push(envelope, to: target) == .sent)
    await relay.forget(token: Data([7]))
    #expect(await relay.push(envelope, to: target) == .tokenGone)
    #expect(await relay.pushes.count == 1)
    #expect(await UnsupportedPushRelay().push(envelope, to: target) == .unsupported)
  }
}
