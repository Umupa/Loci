/// Starts picking an item's key points with `choice`, replacing any picked before, and remembers the choice
/// for next time. Returns at once; `ItemKeyPoints` shows the picking and then the key points.
public struct PickKeyPoints: RemoteCommand {
  public static let name = "library.pickKeyPoints"
  public let item: EntityID
  public let choice: KeyPointChoice

  public init(item: EntityID, choice: KeyPointChoice) {
    self.item = item
    self.choice = choice
  }

  public func run(on handler: any CommandHandler) async throws(HostError) -> Done {
    try await handler.pickKeyPoints(self)
  }
}

/// Pauses picking an item's key points, keeping any analyzed chunks so resuming continues from there.
public struct PauseKeyPoints: RemoteCommand {
  public static let name = "library.pauseKeyPoints"
  public let item: EntityID

  public init(item: EntityID) {
    self.item = item
  }

  public func run(on handler: any CommandHandler) async throws(HostError) -> Done {
    try await handler.pauseKeyPoints(item)
  }
}

/// Resumes picking an item's paused key points from the chunks already analyzed.
public struct ResumeKeyPoints: RemoteCommand {
  public static let name = "library.resumeKeyPoints"
  public let item: EntityID

  public init(item: EntityID) {
    self.item = item
  }

  public func run(on handler: any CommandHandler) async throws(HostError) -> Done {
    try await handler.resumeKeyPoints(item)
  }
}

/// Cancels picking an item's key points and clears its partial progress; previously saved key points stay.
public struct CancelKeyPoints: RemoteCommand {
  public static let name = "library.cancelKeyPoints"
  public let item: EntityID

  public init(item: EntityID) {
    self.item = item
  }

  public func run(on handler: any CommandHandler) async throws(HostError) -> Done {
    try await handler.cancelKeyPoints(item)
  }
}

/// Picks an item's key points with the remembered choice, once it has text to pick from and a model service, unless
/// they were picked already or tried since Loci opened. Asking again does nothing more.
public struct OfferKeyPoints: RemoteCommand {
  public static let name = "library.offerKeyPoints"
  public let item: EntityID

  public init(item: EntityID) {
    self.item = item
  }

  public func run(on handler: any CommandHandler) async throws(HostError) -> Done {
    try await handler.offerKeyPoints(item)
  }
}

/// An item's key points, whether they are being picked, and the choice picking starts with.
public struct ItemKeyPoints: Subscription {
  public static let name = "itemKeyPoints"
  public let item: EntityID

  public init(item: EntityID) {
    self.item = item
  }

  public func value(from handler: any CommandHandler) async throws(HostError) -> KeyPointsPage {
    try await handler.keyPointsPage(item)
  }

  public func isAffected(by changes: Set<ContentChange>) -> Bool {
    changes.contains { change in
      switch change {
      case .item(let id), .itemMedia(let id): id == item
      case .everything: true
      case .translation, .job, .notes, .reading, .media, .follows, .chat: false
      }
    }
  }
}

/// Every item currently picking or paused while picking key points, for the task dock.
public struct AllKeyPointPicking: Subscription {
  public static let name = "keyPoints.picking"

  public init() {}

  public func value(from handler: any CommandHandler) async throws(HostError) -> [EntityID: KeyPointPicking] {
    try await handler.allKeyPointPicking()
  }

  public func isAffected(by changes: Set<ContentChange>) -> Bool {
    changes.contains { change in
      switch change {
      case .item, .itemMedia, .everything: true
      case .translation, .job, .notes, .reading, .media, .follows, .chat: false
      }
    }
  }
}
