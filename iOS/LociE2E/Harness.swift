import Foundation
import XCTest

/// The Mac the app is paired with, run by `PhoneHarness` in the Mac test process. The simulated phone reaches
/// it through the real relay; this test reaches it through the folder `script/ios-e2e` names, writing a
/// command and waiting for its reply. The commands are listed in `HarnessCommand`.
struct Harness {
  let root: URL

  static var current: Harness {
    get throws {
      guard let path = ProcessInfo.processInfo.environment["LOCI_E2E_DIR"], !path.isEmpty else {
        throw HarnessError("LOCI_E2E_DIR is not set; run through script/ios-e2e")
      }
      return Harness(root: URL(filePath: path, directoryHint: .isDirectory))
    }
  }

  /// The link the Mac wrote when it was ready; it pairs one phone, once.
  var firstInvite: String {
    get throws { try String(contentsOf: root.appending(path: "invite.txt"), encoding: .utf8) }
  }

  /// Puts `text` on the simulator's clipboard through `script/ios-e2e`, as if it had been copied on the phone.
  func copy(_ text: String, within timeout: TimeInterval = 10) throws {
    let file = root.appending(path: "clipboard.txt")
    let partial = root.appending(path: ".clipboard.partial")
    try Data(text.utf8).write(to: partial)
    try FileManager.default.moveItem(at: partial, to: file)
    let deadline = Date().addingTimeInterval(timeout)
    while FileManager.default.fileExists(atPath: file.path()) {
      guard Date() < deadline else { throw HarnessError("the clipboard was never copied") }
      Thread.sleep(forTimeInterval: 0.1)
    }
  }

  /// Runs a command on the Mac and gives its reply, as `JSONSerialization` reads it.
  @discardableResult
  func send(_ name: String, _ args: [String: Any] = [:], within timeout: TimeInterval = 30) throws -> Any {
    let number = Int(Date().timeIntervalSince1970 * 1_000_000)
    let request = try JSONSerialization.data(withJSONObject: ["name": name, "args": args])
    let commands = root.appending(path: "commands")
    let partial = commands.appending(path: ".\(number).partial")
    try request.write(to: partial)
    try FileManager.default.moveItem(at: partial, to: commands.appending(path: "\(number).json"))
    let reply = root.appending(path: "replies/\(number).json")
    let deadline = Date().addingTimeInterval(timeout)
    while Date() < deadline {
      if let data = try? Data(contentsOf: reply),
        let answer = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
      {
        guard answer["ok"] as? Bool == true else {
          throw HarnessError("\(name): \(answer["error"] as? String ?? "failed")")
        }
        return answer["value"] ?? NSNull()
      }
      Thread.sleep(forTimeInterval: 0.1)
    }
    throw HarnessError("\(name): no reply within \(Int(timeout)) s")
  }

  /// Asks the Mac again and again until what it says passes `match`, and gives that.
  @discardableResult
  func wait<Value>(
    for name: String, _ args: [String: Any] = [:], within timeout: TimeInterval = 20,
    until match: (Any) -> Value?
  ) throws -> Value {
    let deadline = Date().addingTimeInterval(timeout)
    var last: Any = NSNull()
    while Date() < deadline {
      last = try send(name, args)
      if let value = match(last) { return value }
      Thread.sleep(forTimeInterval: 0.5)
    }
    throw HarnessError("\(name) never matched; last said \(last)")
  }
}

/// What the Mac said, as JSON text, for looking for words in it.
func json(_ value: Any) -> String {
  guard JSONSerialization.isValidJSONObject(value),
    let data = try? JSONSerialization.data(withJSONObject: value, options: [.sortedKeys, .withoutEscapingSlashes])
  else { return "\(value)" }
  return String(decoding: data, as: UTF8.self)
}

struct HarnessError: Error, CustomStringConvertible {
  let description: String

  init(_ description: String) {
    self.description = description
  }
}
