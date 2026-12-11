import Foundation
import LociModel
import LociStore

/// Loci: one run per conversation, made the first time each is needed. Runs keep going with no window open.
actor LociAgent {
  let context: AgentContext
  private var runs: [ConversationRef: AgentRun] = [:]
  /// Items being deleted. Their files are still on disk for a moment, so without this a refresh in that
  /// moment would make them a new run that outlives the deletion.
  private var leaving: Set<ConversationRef> = []

  init(context: AgentContext) {
    self.context = context
  }

  func run(of conversation: ConversationRef) throws(HostError) -> AgentRun {
    let tool: LocalSession
    switch conversation {
    case .main:
      tool = .conversation(conversation)
    case .item(let item):
      guard !leaving.contains(conversation) else { throw .notFound(item.description) }
      if let run = runs[conversation] {
        _ = try attempt { try context.store.itemFolder(item) }
        return run
      }
      _ = try attempt { try context.store.item(item) }
      tool = .conversation(conversation)
    case .course(let course):
      guard !leaving.contains(conversation) else { throw .notFound(course.description) }
      if let run = runs[conversation] {
        guard context.store.courseExists(course) else { throw .notFound(course.description) }
        return run
      }
      _ = try attempt { try context.store.course(course) }
      tool = .conversation(conversation)
    case .project(let project):
      guard !leaving.contains(conversation) else { throw .notFound(project.description) }
      if let run = runs[conversation] {
        _ = try attempt { try context.store.project(project) }
        return run
      }
      _ = try attempt { try context.store.project(project) }
      tool = .conversation(conversation)
    }
    if let run = runs[conversation] { return run }
    let run = try AgentRun(
      owner: .conversation(conversation), work: .turn(conversation), home: conversation.home, session: tool,
      context: context)
    runs[conversation] = run
    return run
  }

  /// A conversation's run if it was made; asking does not make one.
  func existingRun(of conversation: ConversationRef) -> AgentRun? {
    runs[conversation]
  }

  /// Whether a turn is running in any conversation.
  var isWorking: Bool {
    get async { await work != nil }
  }

  /// A turn running in the main conversation, else in any other. The tool is told without what it printed,
  /// which the status does not show.
  var work: LociWork? {
    get async {
      let main = runs[.main].map { [$0] } ?? []
      for run in main + runs.filter({ $0.key != .main }).map(\.value) {
        let active = await run.activeTool
        if active.running {
          return .answering(
            active.tool.map {
              ToolActivity(id: $0.id, name: $0.name, kind: $0.kind, subject: $0.subject, output: "", state: $0.state)
            })
        }
      }
      return nil
    }
  }

  /// Says a line in the conversation as Loci, on its own.
  func tell(_ text: String, in conversation: ConversationRef) async {
    guard let run = try? run(of: conversation) else { return }
    await run.tell(text)
  }

  /// Keeps a line Loci says, with the session it goes in, together with whatever goes with it; `nil` when the
  /// line was said before, or has no conversation to be said in, and only the rest is kept.
  typealias Closing = @Sendable ((message: Message, session: EntityID)?) throws -> Void

  /// Says a line in the conversation as Loci, as the message `id`, kept by `closing` in one write with what goes
  /// with it; nothing is said when that write fails. Said once under `id`, it is not said again.
  func say(_ text: String, in conversation: ConversationRef, as id: EntityID, closing: @escaping Closing)
    async throws(HostError)
  {
    guard let run = try? run(of: conversation) else {
      try attempt { try closing(nil) }
      return
    }
    try await run.say(text, as: id, closing: closing)
  }

  /// Says in the conversation's running turn that Loci put an item into the library.
  func saved(_ item: EntityID, in conversation: ConversationRef) async {
    await runs[conversation]?.saved(item)
  }

  /// Stops Loci answering on an item, course or project that is being deleted. Until `forgotten(_:)`, its
  /// conversation gets no run. The conversation itself stays until the deletion can no longer be undone.
  func forget(_ conversation: ConversationRef) async {
    leaving.insert(conversation)
    if let run = runs.removeValue(forKey: conversation) { await run.close() }
  }

  func forgotten(_ conversation: ConversationRef) {
    leaving.remove(conversation)
  }

  /// Stops every run.
  func close() async {
    for run in runs.values { await run.close() }
    runs = [:]
  }
}
