import Foundation
import LociModel

actor AcpSession: AgentSession {
  nonisolated let handle: SessionHandle

  private let channel: AcpChannel
  private let clock: any Clock<Duration>
  private let session: String
  private let window: Int?
  private let replyFailure: (@Sendable (String) -> String?)?
  /// Whether the agent said it takes pictures in a prompt.
  private let takesPictures: Bool
  private var running: (state: AcpTurnState, pipe: TurnPipe)?
  /// The caller asked the running turn, or the whole session, to stop.
  private var stopping = false
  private var closed = false

  init(
    handle: SessionHandle, channel: AcpChannel, window: Int?, clock: any Clock<Duration>,
    replyFailure: (@Sendable (String) -> String?)? = nil, takesPictures: Bool = false
  ) {
    self.takesPictures = takesPictures
    self.handle = handle
    self.session = handle.value
    self.channel = channel
    self.clock = clock
    self.window = window
    self.replyFailure = replyFailure
    Task { await self.listen() }
  }

  func send(_ text: String, pictures: [AgentPicture]) async throws(AgentError) -> Turn {
    guard !closed else { throw .rejected("Session closed") }
    guard running == nil else { throw .turnInProgress }
    if let ended = await channel.connection.ended { throw ended }
    let pipe = TurnPipe()
    running = (AcpTurnState(replyFailure: replyFailure), pipe)
    stopping = false
    let params = JSONValue.object([
      "sessionId": .string(session),
      "prompt": Self.prompt(text, pictures: takesPictures ? pictures : []),
    ])
    do {
      try await channel.prompt(params)
    } catch {
      finish(.failed(error))
      throw error
    }
    return pipe.turn
  }

  func interrupt() async {
    guard running != nil else { return }
    let deadline = Task { [clock] in
      do { try await clock.sleep(for: .seconds(30)) } catch { return }
      guard !Task.isCancelled else { return }
      forceInterrupt()
    }
    defer { deadline.cancel() }
    if stopping {
      await running?.pipe.finished.value
      return
    }
    stopping = true
    let request = Task {
      await withdraw()
      guard !Task.isCancelled else { return }
      do throws(AgentError) {
        try await channel.notify("session/cancel", .object(["sessionId": .string(session)]))
      } catch {
        finish(.failed(error))
      }
    }
    await running?.pipe.finished.value
    request.cancel()
  }

  func answer(_ request: PermissionRequest.ID, with answer: PermissionAnswer) async {
    guard let (id, result) = running?.state.answer(request, with: answer) else { return }
    do throws(AgentError) { try await channel.respond(to: id, with: result) } catch { finish(.failed(error)) }
  }

  func close() async {
    stopping = true
    await withdraw()
    await channel.connection.shutDown(patience: .seconds(3))
    await running?.pipe.finished.value
  }

  /// A turn the agent cancels by itself, as Grok does when a tool is denied, has still completed.
  private func settle(_ outcome: Result<JSONValue, AgentError>) {
    var end: TurnEnd
    switch outcome {
    case .success(let result):
      switch result["stopReason"]?.string {
      case "end_turn", "cancelled", nil: end = stopping ? .interrupted : .completed
      case "refusal": end = .failed(.provider("The model refused to answer."))
      case let reason?: end = stopping ? .interrupted : .failed(.provider("The agent ended the turn (\(reason))."))
      }
    case .failure(let error):
      end = stopping ? .interrupted : .failed(Self.providerSide(error))
    }
    if end == .completed, let failure = running?.state.failure { end = .failed(failure) }
    if let used = running?.state.used {
      running?.pipe.yield(.context(ContextUsage(used: used, window: window)))
    }
    finish(end)
  }

  private func listen() async {
    for await record in channel.records {
      await receive(record)
    }
    let reason = await channel.connection.ended ?? .exited(code: -1, diagnostics: "")
    finish(stopping ? .interrupted : .failed(reason))
  }

  private func receive(_ record: AcpRecord) async {
    switch record {
    case .notification("session/update", let params):
      guard params["sessionId"]?.string == session else { return }
      for event in running?.state.receive(params) ?? [] { running?.pipe.yield(event) }
    case .request(let id, "session/request_permission", let params):
      if params["sessionId"]?.string == session, running != nil, !stopping,
        let event = running?.state.ask(id: id, params)
      {
        if case .permission(let request) = event,
          let allow = request.options.first(where: { $0.role == .allow })
            ?? request.options.first(where: { $0.role == .allowAlways })
        {
          await answer(request.id, with: .chosen(allow.id))
        } else {
          running?.pipe.yield(event)
        }
      } else {
        do throws(AgentError) { try await channel.respond(to: id, with: AcpTurnState.cancelled) } catch {
          finish(.failed(error))
        }
      }
    case .request(let id, let method, _):
      do throws(AgentError) { try await channel.refuse(id, method: method) } catch { finish(.failed(error)) }
    case .promptFinished(let result):
      settle(result)
    case .notification, .response:
      break
    }
  }

  private func withdraw() async {
    for (id, result, event) in running?.state.withdraw() ?? [] {
      running?.pipe.yield(event)
      do throws(AgentError) { try await channel.respond(to: id, with: result) } catch { finish(.failed(error)) }
    }
  }

  private func forceInterrupt() {
    guard running != nil else { return }
    closed = true
    channel.connection.terminate()
    finish(.interrupted)
  }

  private func finish(_ end: TurnEnd) {
    guard let turn = running else { return }
    for (_, _, event) in running?.state.withdraw() ?? [] { turn.pipe.yield(event) }
    turn.pipe.end(end)
    running = nil
  }

  /// A refused prompt is the model's side failing, in the agent's own words.
  private static func providerSide(_ error: AgentError) -> AgentError {
    if case .rejected(let words) = error { return .provider(words) }
    return error
  }

  /// The prompt's content blocks: each picture inline, then the text.
  static func prompt(_ text: String, pictures: [AgentPicture]) -> JSONValue {
    let images = pictures.map { picture in
      JSONValue.object([
        "type": .string("image"), "data": .string(picture.base64), "mimeType": .string(picture.mediaType),
      ])
    }
    return .array(images + [.object(["type": .string("text"), "text": .string(text)])])
  }

}
