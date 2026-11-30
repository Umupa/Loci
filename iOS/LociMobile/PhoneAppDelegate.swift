import LociClient
import LociGlance
import LociModel
import UIKit
import UserNotifications
import WidgetKit

/// The phone's side of notifications: the token Apple gives, the actions on a card, a card's notification taken
/// back, and what shows while Loci is in front.
@MainActor
final class PhoneAppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
  nonisolated static let card = "loci.card"
  nonisolated static let reply = "loci.reply"

  nonisolated private var folder: MachineFolder? { MachineFolder.shared(in: .main) }

  func application(
    _ application: UIApplication, didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]? = nil
  ) -> Bool {
    let center = UNUserNotificationCenter.current()
    center.delegate = self
    center.setNotificationCategories(Self.categories)
    return true
  }

  /// 开始 opens Loci, where the question shows in the chat; 稍后 and 不要 are done in the background.
  static var categories: Set<UNNotificationCategory> {
    let start = UNNotificationAction(
      identifier: NextUpAction.Choice.start.rawValue, title: String(localized: "push.start"), options: .foreground)
    let later = UNNotificationAction(
      identifier: NextUpAction.Choice.later.rawValue, title: String(localized: "push.later"))
    let decline = UNNotificationAction(
      identifier: NextUpAction.Choice.decline.rawValue, title: String(localized: "push.decline"), options: .destructive)
    return [
      UNNotificationCategory(identifier: card, actions: [start, later, decline], intentIdentifiers: []),
      UNNotificationCategory(identifier: reply, actions: [], intentIdentifiers: []),
    ]
  }

  func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken token: Data) {
    let environment =
      (Bundle.main.object(forInfoDictionaryKey: "LociPushEnvironment") as? String)
      .flatMap(PushRegistration.Environment.init(rawValue:)) ?? .sandbox
    try? folder?.keepPushRegistration(
      PushRegistration(token: token, environment: environment, topic: Bundle.main.bundleIdentifier ?? ""))
  }

  /// A card's notification taken back by the Mac: it goes from the phone too, and from the widgets' glance.
  func application(
    _ application: UIApplication, didReceiveRemoteNotification userInfo: [AnyHashable: Any]
  ) async -> UIBackgroundFetchResult {
    guard let folder, let thread = userInfo["t"] as? String,
      let sealed = (userInfo["l"] as? String).flatMap({ Data(base64Encoded: $0) }),
      let message = PushOpener.open(sealed, thread: thread, in: folder, at: Timestamp(.now)),
      case .withdraw(let card) = message.kind
    else { return .noData }
    if let glance = folder.glance().flatMap({ try? Glance.decoded(from: $0) }),
      let opened = glance.opening(message, from: thread), let data = try? opened.encoded(),
      (try? folder.keepGlance(data)) != nil
    {
      WidgetCenter.shared.reloadAllTimelines()
    }
    let center = UNUserNotificationCenter.current()
    let gone = await center.deliveredNotifications().filter { notification in
      guard case .card(card, _, _, _) = PushRoute(userInfo: notification.request.content.userInfo)?.message else {
        return false
      }
      return true
    }
    center.removeDeliveredNotifications(withIdentifiers: gone.map(\.request.identifier))
    return .newData
  }

  /// While Loci is in front, an answer shows in the chat itself rather than as a banner.
  nonisolated func userNotificationCenter(
    _ center: UNUserNotificationCenter, willPresent notification: UNNotification
  ) async -> UNNotificationPresentationOptions {
    notification.request.content.categoryIdentifier == Self.reply ? [] : [.banner, .list, .sound]
  }

  /// A choice on a card waits in the queue, then goes to the Mac at once if it can be reached in a few seconds;
  /// otherwise the app sends it when it next connects.
  nonisolated func userNotificationCenter(
    _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse
  ) async {
    guard let choice = NextUpAction.Choice(rawValue: response.actionIdentifier),
      let route = PushRoute(userInfo: response.notification.request.content.userInfo)
    else { return }
    await act(choice, on: route)
  }

  private func act(_ choice: NextUpAction.Choice, on route: PushRoute) async {
    guard let folder, let action = route.action(choice, in: folder, id: EntityID(), at: Timestamp(.now)),
      (try? folder.queue(action)) != nil,
      let relay = (Bundle.main.object(forInfoDictionaryKey: "LociRelayURL") as? String).flatMap(URL.init)
    else { return }
    let task = UIApplication.shared.beginBackgroundTask()
    await PairedMacs.briefly(action.machine, as: UIDevice.current.name, relay: relay, folder: folder) { host in
      await ActionSender.send(from: folder, on: action.machine, to: host)
    }
    UIApplication.shared.endBackgroundTask(task)
  }
}
