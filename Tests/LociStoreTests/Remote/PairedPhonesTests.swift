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
