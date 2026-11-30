import Foundation
import LociModel
import LociRemote

/// Opens a push on the phone: with the key this phone shares with the Mac that sent it, only once, and only while
/// it is worth showing. Anything else stays the placeholder the alert came with, which says nothing.
public enum PushOpener {
  /// How many opened pushes are remembered to refuse them a second time.
  public static let remembered = 256

  /// The message, or `nil` when it is not from a paired Mac, not sealed for this phone, past its time, or
  /// already shown. `thread` names the Mac, as the alert's thread does.
  public static func open(_ sealed: Data, thread: String, in folder: MachineFolder, at now: Timestamp) -> PushMessage? {
    guard let mac = folder.roster().first(where: { $0.machine.id.fingerprint == thread }),
      let key = try? folder.deviceKey(),
      let message = try? PushKey(phone: key, mac: mac.address.publicKey).open(sealed),
      message.expires > now, (try? folder.markOpened(message.id)) == true
    else { return nil }
    return message
  }
}

extension MachineFolder {
  var openedFile: URL { root.appending(path: "opened-pushes.json") }

  /// The pushes opened lately, oldest first.
  public func openedPushes() -> [EntityID] {
    list(openedFile)
  }

  /// Whether the push is new: it is remembered either way, the oldest forgotten past `PushOpener.remembered`.
  func markOpened(_ push: EntityID) throws -> Bool {
    var fresh = false
    try change(openedFile) { (opened: [EntityID]) in
      fresh = !opened.contains(push)
      return fresh ? Array((opened + [push]).suffix(PushOpener.remembered)) : opened
    }
    return fresh
  }
}
