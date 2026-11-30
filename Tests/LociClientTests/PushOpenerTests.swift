import Foundation
import LociClient
import LociModel
import LociRemote
import Testing

/// IP-S61, IP-S66: the phone opens what its Mac sealed for it, and nothing else.
struct PushOpenerTests {
  static let now = Timestamp(millisecondsSince1970: 1_800_000_000_000)

  static func message(expires minutes: Int64 = 60) -> PushMessage {
    PushMessage(
      id: EntityID(), kind: .card(EntityID(), version: 1, home: .chat, deadline: nil), title: "Loci", body: "E2B 回信",
      sentAt: now,
      expires: Timestamp(millisecondsSince1970: now.millisecondsSince1970 + minutes * 60_000))
  }

  /// A phone's folder paired with one Mac, and that Mac's key.
  static func withPhone(_ body: (MachineFolder, DeviceKey) throws -> Void) throws {
    try MachineFolderTests.withFolder { folder in
      let mac = try DeviceKey()
      try folder.saveRoster([
        PairedPeer(
          machine: Machine(id: mac.machineID, name: "Mac Studio", model: .studio), address: mac.address,
          pairedAt: now)
      ])
      try body(folder, mac)
    }
  }

  static func sealed(_ message: PushMessage, by mac: DeviceKey, for folder: MachineFolder) throws -> Data {
    try PushKey(mac: mac, phone: folder.deviceKey().publicKey).seal(message)
  }

  @Test func whatItsMacSealedIsOpened() throws {
    try Self.withPhone { folder, mac in
      let message = Self.message()
      let opened = PushOpener.open(
        try Self.sealed(message, by: mac, for: folder), thread: mac.machineID.fingerprint, in: folder, at: Self.now)
      #expect(opened == message)
    }
  }

  @Test func aPushPastItsTimeIsNotShown() throws {
    try Self.withPhone { folder, mac in
      let late = Timestamp(millisecondsSince1970: Self.now.millisecondsSince1970 + 61 * 60_000)
      let sealed = try Self.sealed(Self.message(), by: mac, for: folder)
      #expect(PushOpener.open(sealed, thread: mac.machineID.fingerprint, in: folder, at: late) == nil)
    }
  }

  @Test func thesamePushTwiceIsShownOnce() throws {
    try Self.withPhone { folder, mac in
      let sealed = try Self.sealed(Self.message(), by: mac, for: folder)
      #expect(PushOpener.open(sealed, thread: mac.machineID.fingerprint, in: folder, at: Self.now) != nil)
      #expect(PushOpener.open(sealed, thread: mac.machineID.fingerprint, in: folder, at: Self.now) == nil)
    }
  }

  @Test func aMacNotInTheRosterOpensNothing() throws {
    try Self.withPhone { folder, _ in
      let stranger = try DeviceKey()
      let sealed = try Self.sealed(Self.message(), by: stranger, for: folder)
      #expect(PushOpener.open(sealed, thread: stranger.machineID.fingerprint, in: folder, at: Self.now) == nil)
    }
  }

  @Test func onlyTheLatestHundredsOfOpenedPushesAreRemembered() throws {
    try Self.withPhone { folder, mac in
      for _ in 0..<(PushOpener.remembered + 5) {
        _ = PushOpener.open(
          try Self.sealed(Self.message(), by: mac, for: folder), thread: mac.machineID.fingerprint, in: folder,
          at: Self.now)
      }
      #expect(folder.openedPushes().count == PushOpener.remembered)
    }
  }
}
