import Foundation
import LociModel
import LociRemote
import Synchronization

/// Pushes written as files `xcrun simctl push` delivers to the simulated phone, in place of Apple's service.
/// Live activity pushes cannot be delivered that way, so they are kept but marked by their kind in the name.
final class FolderPushRelay: PushRelay {
  private let folder: HarnessFolder
  private let bundle: String
  private let state = Mutex<(sent: Int, tamperNext: Bool, targets: [PushTarget])>((0, false, []))

  init(folder: HarnessFolder, bundle: String) {
    self.folder = folder
    self.bundle = bundle
  }

  /// The next alert's sealed message has one byte changed, as if someone on the way had touched it.
  func tamperNext() {
    state.withLock { $0.tamperNext = true }
  }

  /// Where each push went, in order.
  var targets: [PushTarget] { state.withLock { $0.targets } }

  func push(_ envelope: PushEnvelope, to target: PushTarget) async -> PushOutcome {
    guard var payload = (try? JSONSerialization.jsonObject(with: envelope.payload)) as? [String: Any] else {
      return .failed("unreadable payload")
    }
    let (number, tamper) = state.withLock { state in
      state.sent += 1
      state.targets.append(target)
      let tamper = state.tamperNext && envelope.kind == .alert
      if tamper { state.tamperNext = false }
      return (state.sent, tamper)
    }
    if tamper, let sealed = (payload["l"] as? String).flatMap({ Data(base64Encoded: $0) }) {
      payload["l"] = Self.changed(sealed).base64EncodedString()
    }
    payload["Simulator Target Bundle"] = bundle
    guard let data = try? JSONSerialization.data(withJSONObject: payload, options: .sortedKeys) else {
      return .failed("unwritable payload")
    }
    let name = String(format: "%04d-%@.apns", number, envelope.kind.rawValue)
    do {
      try folder.write(data, to: folder.pushes.appending(path: name))
      return .sent
    } catch {
      return .failed(error.localizedDescription)
    }
  }

  private static func changed(_ sealed: Data) -> Data {
    var bytes = [UInt8](sealed)
    if !bytes.isEmpty { bytes[bytes.count / 2] ^= 0x01 }
    return Data(bytes)
  }
}
