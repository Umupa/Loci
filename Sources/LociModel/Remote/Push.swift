import Foundation

/// How a phone is reached through Apple's push service: its device token, which push environment and app it is
/// for, and the tokens of its live activities. Kept on the Mac with the phone.
public struct PushRegistration: Hashable, Codable, Sendable {
  public enum Environment: String, Hashable, Codable, Sendable {
    case sandbox, production
  }

  public let token: Data
  public let environment: Environment
  /// The app's bundle identifier, which Apple calls the topic.
  public let topic: String
  public let activities: [ActivityToken]

  public init(token: Data, environment: Environment, topic: String, activities: [ActivityToken] = []) {
    self.token = token
    self.environment = environment
    self.topic = topic
    self.activities = activities
  }
}

/// The push token of one live activity on a phone.
public struct ActivityToken: Hashable, Codable, Sendable {
  public enum Activity: Hashable, Codable, Sendable {
    /// The countdown to a next-up card's deadline.
    case countdown(EntityID)
    /// The companion answering what the phone asked.
    case reply
  }

  public let activity: Activity
  public let token: Data

  public init(_ activity: Activity, token: Data) {
    self.activity = activity
    self.token = token
  }
}

/// What a phone is told in a push, sealed so that only it can read it.
public struct PushMessage: Hashable, Codable, Sendable {
  public enum Kind: Hashable, Codable, Sendable {
    /// A card to deal with; its actions name the version shown. `deadline` is the card's, so the phone can count
    /// down to it; a Mac that does not send it leaves it `nil`.
    case card(EntityID, version: Int, home: Home, deadline: Timestamp?)
    /// The companion answered what the phone asked in `conversation`.
    case reply(ConversationRef)
    /// The card's notification is no longer wanted.
    case withdraw(EntityID)
  }

  public let id: EntityID
  public let kind: Kind
  public let title: String
  public let body: String
  public let sentAt: Timestamp
  /// Past this, a phone that receives it late shows nothing of it.
  public let expires: Timestamp

  public init(id: EntityID, kind: Kind, title: String, body: String, sentAt: Timestamp, expires: Timestamp) {
    self.id = id
    self.kind = kind
    self.title = title
    self.body = body
    self.sentAt = sentAt
    self.expires = expires
  }
}

/// A phone tells the Mac how to reach it with pushes. Only the connection of a paired phone can say this, since
/// only the connection knows which phone is speaking: the Mac's gateway answers it, and a host asked directly
/// refuses it.
public struct RegisterPush: RemoteCommand {
  public static let name = "push.register"
  public let registration: PushRegistration

  public init(_ registration: PushRegistration) {
    self.registration = registration
  }

  public func run(on handler: any CommandHandler) async throws(HostError) -> Done {
    throw .invalidRequest("\(Self.name) is only taken from a paired phone's connection")
  }
}

/// What the activity that says the companion is answering shows, as both the phone and a push from the Mac set
/// it: when the turn began and the kind of work, never its words.
public struct ReplyActivityState: Hashable, Codable, Sendable {
  public let startedAt: Timestamp
  public let doing: DoingKind?

  public init(startedAt: Timestamp, doing: DoingKind? = nil) {
    self.startedAt = startedAt
    self.doing = doing
  }
}
