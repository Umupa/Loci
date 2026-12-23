import Foundation
import LociClient
import LociModel
import LociRemote
import Testing

struct MachineFolderTests {
  static func withFolder(_ body: (MachineFolder) throws -> Void) throws {
    let root = FileManager.default.temporaryDirectory.appending(path: "loci-machines-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: root) }
    try body(MachineFolder(root: root))
  }

  static func peer(_ name: String, key byte: UInt8) -> PairedPeer {
    let address = PeerAddress(
      routeToken: String(repeating: "A", count: 43), publicKey: Data(repeating: byte, count: 32))!
    return PairedPeer(
      machine: Machine(id: MachineID(publicKey: address.publicKey), name: name, model: .studio), address: address,
      pairedAt: Timestamp(millisecondsSince1970: 1_763_337_600_123))
  }

  @Test func theRosterSurvivesARestart() throws {
    try Self.withFolder { folder in
      let peers = [Self.peer("Mac Studio", key: 1), Self.peer("iMac", key: 2)]
      try folder.saveRoster(peers)

      #expect(MachineFolder(root: folder.root).roster() == peers)
    }
  }

  @Test func aRosterFromBeforeTheChoiceOfReachReadsAsAutomatic() throws {
    try Self.withFolder { folder in
      var local = Self.peer("Mac Studio", key: 1)
      local.reach = .localOnly
      try folder.saveRoster([local, Self.peer("iMac", key: 2)])
      let file = folder.root.appending(path: "machines.json")
      let written = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [[String: Any]])
      try JSONSerialization.data(withJSONObject: written.map { $0.filter { $0.key != "reach" } }).write(to: file)

      #expect(MachineFolder(root: folder.root).roster().map(\.reach) == [.automatic, .automatic])
    }
  }

  @Test func theReachOfEachMacIsKept() throws {
    try Self.withFolder { folder in
      var local = Self.peer("Mac Studio", key: 1)
      local.reach = .localOnly
      try folder.saveRoster([local])

      #expect(MachineFolder(root: folder.root).roster().map(\.reach) == [.localOnly])
    }
  }

  @Test func withoutARosterNoMacIsPaired() throws {
    try Self.withFolder { folder in
      #expect(folder.roster().isEmpty)
    }
  }

  @Test func whatWasSeenIsKeptPerMacAndForgottenWithIt() throws {
    try Self.withFolder { folder in
      let studio = Self.peer("Mac Studio", key: 1).machine.id
      let imac = Self.peer("iMac", key: 2).machine.id
      try folder.cache(Data("studio".utf8), as: "item.list", request: Data("{}".utf8), on: studio)
      try folder.cache(Data("imac".utf8), as: "item.list", request: Data("{}".utf8), on: imac)

      #expect(folder.cached("item.list", request: Data("{}".utf8), on: studio) == Data("studio".utf8))
      #expect(folder.cached("item.list", request: Data("{\"x\":1}".utf8), on: studio) == nil)
      try folder.forget(studio)
      #expect(folder.cached("item.list", request: Data("{}".utf8), on: studio) == nil)
      #expect(folder.cached("item.list", request: Data("{}".utf8), on: imac) == Data("imac".utf8))
    }
  }

  @Test func theDeviceKeyIsMadeOnceAndReadBack() throws {
    try Self.withFolder { folder in
      let made = try folder.deviceKey()

      #expect(try MachineFolder(root: folder.root).deviceKey().machineID == made.machineID)
    }
  }

  @Test func aFileIsSentInPiecesOfTheAskedSize() async throws {
    let root = FileManager.default.temporaryDirectory.appending(path: "loci-pieces-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let file = root.appending(path: "talk.mov")
    try Data("abcdef".utf8).write(to: file)

    var pieces: [Data] = []
    for try await piece in try MachineFolder.pieces(of: file, size: 4) { pieces.append(piece) }
    #expect(pieces == [Data("abcd".utf8), Data("ef".utf8)])
  }

  @Test func aProcessThatNamesNoAppGroupHasNoSharedFolder() {
    #expect(MachineFolder.shared(in: Bundle(for: BundleMarker.self)) == nil)
  }

  @Test func offlineCacheEvictsLeastRecentlyUsedEntriesOverBudget() async throws {
    let root = FileManager.default.temporaryDirectory.appending(path: "loci-machines-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: root) }
    let folder = MachineFolder(root: root)
    let studio = Self.peer("Mac Studio", key: 1).machine.id
    let payload = Data(repeating: 0x41, count: 64)
    let reqA = Data("{\"id\":\"a\"}".utf8)
    let reqB = Data("{\"id\":\"b\"}".utf8)
    let reqC = Data("{\"id\":\"c\"}".utf8)

    #expect(MachineFolder.cacheByteLimit == 512 * 1024 * 1024)
    try folder.cache(payload, as: "read.item", request: reqA, on: studio, limit: 140)
    try await Task.sleep(for: .milliseconds(25))
    try folder.cache(payload, as: "read.item", request: reqB, on: studio, limit: 140)
    try await Task.sleep(for: .milliseconds(25))
    #expect(folder.cached("read.item", request: reqA, on: studio) == payload)
    try await Task.sleep(for: .milliseconds(25))
    try folder.cache(payload, as: "read.item", request: reqC, on: studio, limit: 140)

    #expect(folder.cached("read.item", request: reqA, on: studio) == payload)
    #expect(folder.cached("read.item", request: reqB, on: studio) == nil)
    #expect(folder.cached("read.item", request: reqC, on: studio) == payload)
  }
}

private final class BundleMarker {}
