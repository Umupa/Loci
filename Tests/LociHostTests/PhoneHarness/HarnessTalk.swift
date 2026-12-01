import Foundation
import LociModel

@testable import LociHost

extension HarnessCommand {
  /// The chat as the Mac has it, and every card of the chat's deck wherever it is now: kept, put off, declined,
  /// started.
  static let talk: [HarnessCommand] = [
    replying("conversation") { mac, _ in try await mac.now(OneConversation(.main)) },
    replying("cards") { mac, _ in try mac.local.database.nextUps(of: [.chat]) },
  ]
}
