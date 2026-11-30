import Foundation
import LociModel

/// Where an opened push leads, kept in the notification so its actions and a tap can find the card or the
/// conversation again without opening the push a second time.
public struct PushRoute: Hashable, Sendable {
  public let message: PushMessage.Kind
  /// The fingerprint of the Mac that sent it.
  public let mac: String

  public init(message: PushMessage, mac: String) {
    self.message = message.kind
    self.mac = mac
  }

  init(kind: PushMessage.Kind, mac: String) {
    message = kind
    self.mac = mac
  }

  public var userInfo: [String: String] {
    var info = ["mac": mac]
    if let kind = try? JSONEncoder().encode(message) { info["kind"] = String(decoding: kind, as: UTF8.self) }
    return info
  }

  public init?(userInfo: [AnyHashable: Any]) {
    guard let mac = userInfo["mac"] as? String, let kind = (userInfo["kind"] as? String).map({ Data($0.utf8) }),
      let message = try? JSONDecoder().decode(PushMessage.Kind.self, from: kind)
    else { return nil }
    self.init(kind: message, mac: mac)
  }

  /// The card a notification's 开始, 稍后 or 不要 acts on, as the choice waiting for the Mac.
  public func action(_ choice: NextUpAction.Choice, in folder: MachineFolder, id: EntityID, at time: Timestamp)
    -> NextUpAction?
  {
    guard case .card(let card, let version, _, _) = message,
      let machine = folder.roster().first(where: { $0.machine.id.fingerprint == mac })?.machine.id
    else { return nil }
    return NextUpAction(id: id, machine: machine, card: card, version: version, choice: choice, at: time)
  }
}

extension MachineFolder {
  /// A file for the notification of `push` to show, which the system then moves away.
  public func attachment(_ data: Data, named name: String, for push: EntityID) throws -> URL {
    let file = root.appending(path: "Attachments").appending(path: push.description).appending(path: name)
    try write(data, to: file)
    return file
  }
}
