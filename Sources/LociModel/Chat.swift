/// One turn of the chat about an item: what the reader asked, or what the tool model answered.
public struct ChatMessage: Hashable, Codable, Sendable, Identifiable {
  public enum Role: String, Hashable, Codable, Sendable {
    case reader, model
  }

  public let id: EntityID
  public let role: Role
  public let text: String
  public let at: Timestamp

  public init(id: EntityID, role: Role, text: String, at: Timestamp) {
    self.id = id
    self.role = role
    self.text = text
    self.at = at
  }
}

/// The answer the tool model is giving now, or why it could not.
public enum ChatAnswer: Hashable, Codable, Sendable {
  /// The words that have come so far.
  case writing(String)
  case failed(String)
}

/// The chat about one item: what was said, the answer under way, and the model that answers.
public struct ChatPage: Hashable, Codable, Sendable {
  public let messages: [ChatMessage]
  public let answer: ChatAnswer?
  /// The model answers come from; `nil` when the model services are not configured.
  public let model: ModelChoice?

  public init(messages: [ChatMessage], answer: ChatAnswer?, model: ModelChoice?) {
    self.messages = messages
    self.answer = answer
    self.model = model
  }

  /// The last question has no answer and none is being written, so it can be answered again.
  public var unanswered: Bool {
    guard messages.last?.role == .reader else { return false }
    if case .writing = answer { return false }
    return true
  }
}

/// Asks the tool model about an item, with its title, text, key points and highlights in mind. Returns once the
/// question is kept; `ItemChat` shows the answer as it is written.
public struct AskAboutItem: RemoteCommand {
  public static let name = "library.askAboutItem"
  public let item: EntityID
  public let question: String

  public init(item: EntityID, question: String) {
    self.item = item
    self.question = question
  }

  public func run(on handler: any CommandHandler) async throws(HostError) -> Done {
    try await handler.askAboutItem(self)
  }
}

/// Answers the item's last question again, after its answer failed or was cut off.
public struct AnswerAgain: RemoteCommand {
  public static let name = "library.answerAgain"
  public let item: EntityID

  public init(item: EntityID) {
    self.item = item
  }

  public func run(on handler: any CommandHandler) async throws(HostError) -> Done {
    try await handler.answerAgain(item)
  }
}

/// Forgets the chat about an item, stopping any answer under way.
public struct ClearChat: RemoteCommand {
  public static let name = "library.clearChat"
  public let item: EntityID

  public init(item: EntityID) {
    self.item = item
  }

  public func run(on handler: any CommandHandler) async throws(HostError) -> Done {
    try await handler.clearChat(item)
  }
}

/// The chat about an item, kept current while an answer is written.
public struct ItemChat: Subscription {
  public static let name = "itemChat"
  public let item: EntityID

  public init(item: EntityID) {
    self.item = item
  }

  public func value(from handler: any CommandHandler) async throws(HostError) -> ChatPage {
    try await handler.chatPage(item)
  }

  public func isAffected(by changes: Set<ContentChange>) -> Bool {
    changes.contains { change in
      switch change {
      case .chat(let id): id == item
      case .everything: true
      case .item, .itemMedia, .translation, .job, .notes, .reading, .media, .follows: false
      }
    }
  }
}
