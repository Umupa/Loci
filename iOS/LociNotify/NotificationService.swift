import LociClient
import LociGlance
import LociModel
import UserNotifications

/// Opens what a Mac sealed for this phone and shows it in place of the placeholder the alert came with. What
/// cannot be opened (not from a paired Mac, changed, past its time, or already shown) keeps the placeholder.
final class NotificationService: UNNotificationServiceExtension {
  override func didReceive(
    _ request: UNNotificationRequest, withContentHandler contentHandler: @escaping (UNNotificationContent) -> Void
  ) {
    guard let folder = MachineFolder.shared(group: SharedGroup.id),
      let sealed = (request.content.userInfo["l"] as? String).flatMap({ Data(base64Encoded: $0) }),
      let message = PushOpener.open(
        sealed, thread: request.content.threadIdentifier, in: folder, at: Timestamp(.now))
    else { return contentHandler(request.content) }
    let content = request.content.mutableCopy() as? UNMutableNotificationContent ?? UNMutableNotificationContent()
    content.title = message.title
    content.body = message.body
    content.userInfo = PushRoute(message: message, mac: request.content.threadIdentifier).userInfo
    if let attachment = Self.avatar(in: folder, for: message.id) { content.attachments = [attachment] }
    contentHandler(content)
  }

  /// The companion's picture from what the app last wrote for the widgets.
  private static func avatar(in folder: MachineFolder, for push: EntityID) -> UNNotificationAttachment? {
    guard let picture = folder.glance().flatMap({ try? Glance.decoded(from: $0) })?.avatar,
      let file = try? folder.attachment(picture, named: "avatar.png", for: push)
    else { return nil }
    return try? UNNotificationAttachment(identifier: "avatar", url: file)
  }
}
