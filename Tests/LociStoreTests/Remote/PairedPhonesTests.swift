import Foundation
import LociModel
import LociStore
import Testing

struct PairedPhonesTests {
  static func withPhones(_ body: (PairedPhones) throws -> Void) throws {
    let root = FileManager.default.temporaryDirectory.appending(path: "loci-phones-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: root) }
    try body(PairedPhones(root: root))
  }

  static func phone(_ name: String, key byte: UInt8) -> PairedPhone {
    let key = Data(repeating: byte, count: 32)
    return PairedPhone(
      phone: Phone(id: PhoneID(publicKey: key), name: name), publicKey: key,
      pairedAt: Timestamp(millisecondsSince1970: 1_763_337_600_123))
  }

  @Test func thePhonesSurviveARestart() throws {
    try Self.withPhones { phones in
      let paired = [Self.phone("iPhone", key: 1), Self.phone("iPhone mini", key: 2)]
      try phones.save(paired)

      #expect(PairedPhones(root: phones.root).load() == paired)
    }
  }

  @Test func withoutAListNoPhoneIsPaired() throws {
    try Self.withPhones { phones in
      #expect(phones.load().isEmpty)
    }
  }

  @Test func thePhonesDoNotTouchTheRosterOfMacs() throws {
    try Self.withPhones { phones in
      try phones.save([Self.phone("iPhone", key: 1)])

      #expect(
        !FileManager.default.fileExists(
          atPath: phones.root.appending(path: "machines.json").path(percentEncoded: false)))
    }
  }
}

struct PushRegistrationStorageTests {
  static func withRoot(_ body: (URL) throws -> Void) throws {
    let root = FileManager.default.temporaryDirectory.appending(path: "loci-push-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: root) }
    try body(root)
  }

  @Test func aPhoneWithoutAPushRegistrationStillLoads() throws {
    try Self.withRoot { root in
      let phones = PairedPhones(root: root)
      try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
      let id = PhoneID(publicKey: Data(repeating: 1, count: 32))
      let older = """
        [{"phone":{"id":"\(id.description)","name":"iPhone"},"publicKey":"\(Data(repeating: 1, count: 32).base64EncodedString())","pairedAt":"2026-11-30T09:00:00.000Z"}]
        """
      try Data(older.utf8).write(to: root.appending(path: "phones.json"))

      #expect(phones.load().map(\.phone.name) == ["iPhone"])
      #expect(phones.load().first?.push == nil)
    }
  }

  @Test func aPushRegistrationIsKeptWithThePhone() throws {
    try Self.withRoot { root in
      let phones = PairedPhones(root: root)
      var phone = PairedPhone(
        phone: Phone(id: PhoneID(publicKey: Data(repeating: 1, count: 32)), name: "iPhone"),
        publicKey: Data(repeating: 1, count: 32), pairedAt: Timestamp(millisecondsSince1970: 0))
      phone.push = PushRegistration(
        token: Data([1, 2]), environment: .sandbox, topic: "com.loci.mobile.dev",
        activities: [ActivityToken(.reply, token: Data([3]))])
      try phones.save([phone])

      #expect(phones.load() == [phone])
    }
  }

  @Test func theLedgerIsKeptAcrossRestarts() throws {
    try Self.withRoot { root in
      let ledger = PushLedger(cards: ["abc": [EntityID()]], ended: [Data([1])])
      try PushLedgerFile(root: root).save(ledger)

      #expect(PushLedgerFile(root: root).load() == ledger)
      #expect(PushLedgerFile(root: root.appending(path: "none")).load() == PushLedger())
    }
  }
}
