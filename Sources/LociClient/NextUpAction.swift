import Foundation
import LociModel

/// What the person chose on a card's notification, waiting for the Mac.
public struct NextUpAction: Hashable, Codable, Sendable, Identifiable {
  public enum Choice: String, Hashable, Codable, Sendable {
    case start, later, decline
  }

  public let id: EntityID
  public let machine: MachineID
  public let card: EntityID
  /// The version of the card the notification showed; the Mac refuses a choice on any other.
  public let version: Int
  public let choice: Choice
  public let at: Timestamp

  public init(id: EntityID, machine: MachineID, card: EntityID, version: Int, choice: Choice, at: Timestamp) {
    self.id = id
    self.machine = machine
    self.card = card
    self.version = version
    self.choice = choice
    self.at = at
  }

  /// 「稍后」 is the deck's 「一小时后」.
  func send(to host: any LociModel.Host) async throws(HostError) {
    switch choice {
    case .start: _ = try await host.run(StartNextUp(card, version: version))
    case .later: _ = try await host.run(SetNextUp(card, .later(.after(minutes: 60)), version: version))
    case .decline: _ = try await host.run(SetNextUp(card, .decline, version: version))
    }
  }
}

extension MachineFolder {
  var actionsFile: URL { root.appending(path: "actions.json") }
  var pushFile: URL { root.appending(path: "push.json") }

  public func actions() -> [NextUpAction] {
    list(actionsFile)
  }

  public func queue(_ action: NextUpAction) throws {
    try change(actionsFile) { (actions: [NextUpAction]) in actions + [action] }
  }

  func clear(_ done: Set<EntityID>) throws {
    try change(actionsFile) { (actions: [NextUpAction]) in actions.filter { !done.contains($0.id) } }
  }

  /// How Apple reaches this phone, as the app last learned it.
  public func pushRegistration() -> PushRegistration? {
    read(pushFile).flatMap { try? JSONDecoder().decode(PushRegistration.self, from: $0) }
  }

  /// Keeps the phone's token, and the live activity tokens kept before.
  public func keepPushRegistration(_ registration: PushRegistration) throws {
    let activities = pushRegistration()?.activities ?? registration.activities
    try keep(
      PushRegistration(
        token: registration.token, environment: registration.environment, topic: registration.topic,
        activities: activities))
  }

  /// Keeps a live activity's token in place of the one before for the same activity.
  public func keepActivityToken(_ token: ActivityToken) throws {
    guard let current = pushRegistration() else { return }
    try keep(
      PushRegistration(
        token: current.token, environment: current.environment, topic: current.topic,
        activities: current.activities.filter { $0.activity != token.activity } + [token]))
  }

  private func keep(_ registration: PushRegistration) throws {
    try write(JSONEncoder().encode(registration), to: pushFile)
  }
}

/// Sends what was chosen on notifications to a Mac, in order. A choice the Mac takes, or refuses because the card
/// changed or is gone, leaves the queue; the first that finds the Mac offline stops, and the rest wait.
public enum ActionSender {
  public static func send(from folder: MachineFolder, on machine: MachineID, to host: any LociModel.Host) async {
    var finished: Set<EntityID> = []
    for action in folder.actions() where action.machine == machine {
      do throws(HostError) {
        try await action.send(to: host)
        finished.insert(action.id)
      } catch .offline {
        break
      } catch .invalidRequest, .notFound, .olderMac {
        finished.insert(action.id)
      } catch {
        continue
      }
    }
    try? folder.clear(finished)
  }
}
