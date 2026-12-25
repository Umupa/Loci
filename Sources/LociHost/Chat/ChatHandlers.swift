import Foundation
import LociModel

extension LocalHost {
  public func chatPage(_ item: EntityID) async throws(HostError) -> ChatPage {
    try await library.chat.page(item)
  }

  public func askAboutItem(_ command: AskAboutItem) async throws(HostError) -> Done {
    try await library.chat.ask(command.question, about: command.item)
    return Done()
  }

  public func answerAgain(_ item: EntityID) async throws(HostError) -> Done {
    try await library.chat.answerAgain(item)
    return Done()
  }

  public func clearChat(_ item: EntityID) async throws(HostError) -> Done {
    try await library.chat.clear(item)
    return Done()
  }
}
