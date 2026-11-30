import ActivityKit
import UIKit
import UserNotifications

/// Asking for notifications and starting live activities that pushes can reach.
@MainActor
enum PushSetup {
  /// Asks once, after a Mac is paired, whether Loci may notify; then lets Apple give the phone its token.
  static func ask() async {
    let center = UNUserNotificationCenter.current()
    var status = await center.notificationSettings().authorizationStatus
    if status == .notDetermined {
      _ = try? await center.requestAuthorization(options: [.alert, .sound, .badge])
      status = await center.notificationSettings().authorizationStatus
    }
    guard status == .authorized || status == .provisional else { return }
    UIApplication.shared.registerForRemoteNotifications()
  }

  /// The activity started so that the Mac's pushes can change and end it; a phone that cannot take pushes still
  /// gets it, ended by the app instead.
  static func request<Attributes: ActivityAttributes>(
    _ attributes: Attributes, content: ActivityContent<Attributes.ContentState>
  ) -> Activity<Attributes>? {
    (try? Activity.request(attributes: attributes, content: content, pushType: .token))
      ?? (try? Activity.request(attributes: attributes, content: content))
  }
}
