import CryptoKit
import Foundation
import LociModel
import LociRemote
import os

/// What a device keeps about the Macs it is paired with, outside the Loci folder because none of it is its
/// own material: the roster, what was last seen of each Mac for reading while it is offline, and on a phone
/// what its widgets show and the ticks they made. This is the only file outside LociStore that touches the
/// disk: the iPhone has no LociStore.
public struct MachineFolder: Sendable {
  public let root: URL
  let panelOrders: PanelOrderCache

  public init(root: URL) {
    self.root = root
    panelOrders = PanelOrderCache()
  }

  /// The folder in the App Group container that the app and its widgets share; `nil` when the process has no
  /// such group.
  public static func shared(group: String) -> MachineFolder? {
    FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group).map {
      MachineFolder(root: $0.appending(path: "Loci", directoryHint: .isDirectory))
    }
  }

  /// The shared folder of the App Group that `bundle` names under `LociAppGroup` in its Info.plist; `nil` when
  /// it names none or the process has no such group.
  public static func shared(in bundle: Bundle) -> MachineFolder? {
    (bundle.object(forInfoDictionaryKey: "LociAppGroup") as? String).flatMap(shared(group:))
  }

  var rosterFile: URL { root.appending(path: "machines.json") }

  var deviceKeyFile: URL { root.appending(path: "device.key") }

  func cacheFolder(of machine: MachineID) -> URL {
    root.appending(path: "Machines", directoryHint: .isDirectory).appending(path: machine.fingerprint)
  }

  func write(_ data: Data, to url: URL, options: Data.WritingOptions = .atomic) throws {
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try data.write(to: url, options: options)
  }

  func read(_ url: URL) -> Data? {
    try? Data(contentsOf: url)
  }

  /// Writes `pieces` as they come into a file beside `url`, and only once they all came, puts it at `url`. A
  /// stream that fails leaves no file behind.
  func write(_ pieces: AsyncThrowingStream<Data, any Error>, to url: URL) async throws {
    let files = FileManager.default
    try files.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    let partial = url.appendingPathExtension("partial")
    files.createFile(atPath: partial.path(percentEncoded: false), contents: nil)
    do {
      let handle = try FileHandle(forWritingTo: partial)
      defer { try? handle.close() }
      for try await piece in pieces { try handle.write(contentsOf: piece) }
    } catch {
      try? files.removeItem(at: partial)
      throw error
    }
    if files.fileExists(atPath: url.path(percentEncoded: false)) { try files.removeItem(at: url) }
    try files.moveItem(at: partial, to: url)
  }

  /// The files directly in `folder`, none when there is no such folder.
  func files(in folder: URL) -> [URL] {
    (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
  }

  func remove(_ url: URL) throws {
    guard FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) else { return }
    try FileManager.default.removeItem(at: url)
  }

  /// Modification time, byte size, and inode of `url` for validating in-memory caches against external disk edits.
  func fileStamp(_ url: URL) -> FileStamp? {
    guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path(percentEncoded: false)) else {
      return nil
    }
    let modified = (attributes[.modificationDate] as? Date)?.timeIntervalSinceReferenceDate ?? 0
    let size = (attributes[.size] as? NSNumber)?.uint64Value ?? 0
    let inode = (attributes[.systemFileNumber] as? NSNumber)?.uint64Value ?? 0
    return FileStamp(modified: modified, size: size, inode: inode)
  }
}

struct FileStamp: Equatable, Sendable {
  let modified: TimeInterval
  let size: UInt64
  let inode: UInt64
}

/// Stat-validated in-memory cache of `panel-order.json` files shared across every `FolderPanelOrder` made from a
/// `MachineFolder`.
final class PanelOrderCache: Sendable {
  private struct Entry: Sendable {
    let stamp: FileStamp?
    let orders: [String: [PanelPlace]]
  }

  private let entries = OSAllocatedUnfairLock(initialState: [URL: Entry]())

  func orders(at file: URL, stamp: FileStamp?) -> [String: [PanelPlace]]? {
    entries.withLock { map in
      guard let entry = map[file], entry.stamp == stamp else { return nil }
      return entry.orders
    }
  }

  func store(_ orders: [String: [PanelPlace]], at file: URL, stamp: FileStamp?) {
    entries.withLock { $0[file] = Entry(stamp: stamp, orders: orders) }
  }

  func clear(_ file: URL) {
    entries.withLock { _ = $0.removeValue(forKey: file) }
  }
}

/// A Mac in the roster, as it is kept on disk.
public struct PairedPeer: Hashable, Codable, Sendable {
  public let machine: Machine
  public let address: PeerAddress
  public let pairedAt: Timestamp
  /// Automatic in a roster written before there was a choice.
  public var reach: Reach
  /// Where the Mac last said it can be dialed straight; none in a roster written before it said.
  public var addresses: [DirectAddress]

  public init(
    machine: Machine, address: PeerAddress, pairedAt: Timestamp, reach: Reach = .automatic,
    addresses: [DirectAddress] = []
  ) {
    self.machine = machine
    self.address = address
    self.pairedAt = pairedAt
    self.reach = reach
    self.addresses = addresses
  }

  private enum CodingKeys: String, CodingKey { case machine, address, pairedAt, reach, addresses }

  public init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    machine = try container.decode(Machine.self, forKey: .machine)
    address = try container.decode(PeerAddress.self, forKey: .address)
    pairedAt = try container.decode(Timestamp.self, forKey: .pairedAt)
    reach = try container.decodeIfPresent(Reach.self, forKey: .reach) ?? .automatic
    addresses = try container.decodeIfPresent([DirectAddress].self, forKey: .addresses) ?? []
  }
}

extension MachineFolder {
  /// In the order they were paired. An unreadable roster is empty: pairing again is the remedy.
  public func roster() -> [PairedPeer] {
    read(rosterFile).flatMap { try? JSONDecoder().decode([PairedPeer].self, from: $0) } ?? []
  }

  public func saveRoster(_ peers: [PairedPeer]) throws {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    try write(encoder.encode(peers), to: rosterFile)
  }

  /// What was last seen of a reply or a subscription on another Mac, by its name and request.
  public func cached(_ name: String, request: Data, on machine: MachineID) -> Data? {
    read(cacheFile(name, request: request, on: machine))
  }

  public func cache(_ value: Data, as name: String, request: Data, on machine: MachineID) throws {
    try write(value, to: cacheFile(name, request: request, on: machine))
  }

  /// Everything kept about a Mac that was removed.
  public func forget(_ machine: MachineID) throws {
    let folder = cacheFolder(of: machine)
    panelOrders.clear(folder.appending(path: "panel-order.json"))
    guard FileManager.default.fileExists(atPath: folder.path(percentEncoded: false)) else { return }
    try FileManager.default.removeItem(at: folder)
  }

  /// The device's key, made and kept here the first time. A device that keeps its keys elsewhere, as a Mac
  /// does in its secrets folder, does not use this.
  public func deviceKey() throws -> DeviceKey {
    if let stored = read(deviceKeyFile) { return try DeviceKey(rawRepresentation: stored) }
    let key = try DeviceKey()
    try write(
      key.rawRepresentation, to: deviceKeyFile, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    return key
  }

  /// A file on this device in pieces of at most `size` bytes, read as they are sent.
  public static func pieces(of file: URL, size: Int) throws -> AsyncThrowingStream<Data, any Error> {
    let handle = try FileHandle(forReadingFrom: file)
    return AsyncThrowingStream {
      guard let piece = try handle.read(upToCount: size), !piece.isEmpty else {
        try handle.close()
        return nil
      }
      return piece
    }
  }

  private func cacheFile(_ name: String, request: Data, on machine: MachineID) -> URL {
    var hasher = SHA256()
    hasher.update(data: Data(name.utf8))
    hasher.update(data: Data([0]))
    hasher.update(data: request)
    let digest = hasher.finalize()
    let hex: [UInt8] = [
      0x30, 0x31, 0x32, 0x33, 0x34, 0x35, 0x36, 0x37, 0x38, 0x39, 0x61, 0x62, 0x63, 0x64, 0x65, 0x66,
    ]
    var chars: [UInt8] = []
    chars.reserveCapacity(64)
    for byte in digest {
      chars.append(hex[Int(byte >> 4)])
      chars.append(hex[Int(byte & 0x0F)])
    }
    return cacheFolder(of: machine).appending(path: "\(String(decoding: chars, as: UTF8.self)).json")
  }
}
