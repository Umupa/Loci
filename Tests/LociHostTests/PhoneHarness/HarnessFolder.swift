import Foundation
import LociModel

/// The folder a phone's end-to-end run shares with this Mac: named by `LOCI_E2E_DIR`.
///
/// - `invite.txt`: the link that pairs the phone, written when the Mac is ready.
/// - `commands/<n>.json`: `{"name": …, "args": {…}}`, written by the UI test; each is run once, in order.
/// - `replies/<n>.json`: `{"ok": true, "value": …}` or `{"ok": false, "error": …}`, for the command of the same `n`.
/// - `pushes/<n>.apns`: each push the Mac sent, as `xcrun simctl push` takes it; the script delivers and moves it.
/// - `media/`: files the seed serves, such as the podcast's audio.
struct HarnessFolder: Sendable {
  let root: URL

  static var current: HarnessFolder? {
    guard let path = ProcessInfo.processInfo.environment["LOCI_E2E_DIR"], !path.isEmpty else { return nil }
    return HarnessFolder(root: URL(filePath: path, directoryHint: .isDirectory))
  }

  var invite: URL { root.appending(path: "invite.txt") }
  var commands: URL { root.appending(path: "commands") }
  var replies: URL { root.appending(path: "replies") }
  var pushes: URL { root.appending(path: "pushes") }
  var media: URL { root.appending(path: "media") }

  func prepare() throws {
    for folder in [commands, replies, pushes, media] {
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }
  }

  func write(_ data: Data, to file: URL) throws {
    let partial = file.deletingLastPathComponent().appending(path: ".\(file.lastPathComponent).partial")
    try data.write(to: partial)
    _ = try FileManager.default.replaceItemAt(file, withItemAt: partial)
  }

  /// The commands not answered yet, oldest first.
  func waiting() -> [(number: Int, request: HarnessRequest)] {
    let names = (try? FileManager.default.contentsOfDirectory(atPath: commands.path())) ?? []
    return names.compactMap { name -> (Int, HarnessRequest)? in
      guard name.hasSuffix(".json"), let number = Int(name.dropLast(5)),
        !FileManager.default.fileExists(atPath: replies.appending(path: name).path()),
        let data = try? Data(contentsOf: commands.appending(path: name)),
        let request = try? JSONDecoder().decode(HarnessRequest.self, from: data)
      else { return nil }
      return (number, request)
    }
    .sorted { $0.0 < $1.0 }
  }

  func answer(_ number: Int, with reply: HarnessReply) throws {
    try write(try JSONEncoder().encode(reply), to: replies.appending(path: "\(number).json"))
  }
}

struct HarnessRequest: Codable, Sendable {
  let name: String
  let args: JSONValue?
}

struct HarnessReply: Codable, Sendable {
  let ok: Bool
  let value: JSONValue?
  let error: String?

  static func done(_ value: JSONValue = .null) -> HarnessReply {
    HarnessReply(ok: true, value: value, error: nil)
  }

  static func failed(_ error: String) -> HarnessReply {
    HarnessReply(ok: false, value: nil, error: error)
  }
}
