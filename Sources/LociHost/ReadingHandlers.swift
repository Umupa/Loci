import LociModel
import LociStore

extension LocalHost {
  public func search(_ command: Search) async throws(HostError) -> [SearchHit] {
    try attempt { try database.search(command.text, limit: command.limit) }
  }

  public func readingState(of content: ContentRef) async throws(HostError) -> ReadingState? {
    try attempt { try database.readingState(of: content) }
  }

  public func allReadingStates() async throws(HostError) -> [EntityID: ReadingState] {
    try attempt { try database.allReadingStates() }
  }

  /// Reading state lives only in the database, so no file change tells the subscriptions; this does.
  public func saveReadingPosition(_ command: SaveReadingPosition) async throws(HostError) -> Done {
    try attempt {
      let finished = try database.readingState(of: command.content)?.finished ?? false
      try database.save(
        ReadingState(position: command.position, finished: finished, updatedAt: environment.now()),
        for: command.content)
    }
    await hub.refresh([.reading(command.content)])
    return Done()
  }

  /// Marks the content as finished.
  public func markRead(_ content: ContentRef) async throws(HostError) -> Done {
    let before = try attempt { try database.readingState(of: content) }
    try attempt {
      try database.save(
        ReadingState(position: before?.position, finished: true, updatedAt: environment.now()), for: content)
    }
    await hub.refresh([.reading(content)])
    return Done()
  }
}
