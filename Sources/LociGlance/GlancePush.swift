import Foundation
import LociModel

extension Glance {
  /// The glance after a push from `mac` (its fingerprint) was opened, or `nil` when the push changes nothing it
  /// shows. A card with a deadline still ahead joins the deadlines, counted from when it was sent; a card taken
  /// back leaves them; the push's title is the companion's name. A push from another Mac, or sent before the app
  /// wrote this glance, changes nothing: what the app wrote is newer. The rest stays as the app wrote it, until
  /// the app writes again.
  public func opening(_ message: PushMessage, from mac: String) -> Glance? {
    guard mac == self.mac.id.fingerprint, message.sentAt > writtenAt else { return nil }
    var deadlines = deadlines
    switch message.kind {
    case .card(let id, _, _, let deadline):
      if let deadline, deadline > message.sentAt, !deadlines.contains(where: { $0.id == id }) {
        deadlines.append(GlanceDeadline(id: id, what: message.body, deadline: deadline, since: message.sentAt))
        deadlines.sort { ($0.deadline, $0.id) < ($1.deadline, $1.id) }
      }
    case .withdraw(let id):
      deadlines.removeAll { $0.id == id }
    case .reply:
      break
    }
    guard deadlines != self.deadlines || message.title != companion else { return nil }
    return Glance(
      mac: self.mac, online: online, companion: message.title, avatar: avatar, panels: panels, deadlines: deadlines,
      writtenAt: writtenAt)
  }
}
