import Foundation
import LociClient
import LociModel
import LociRemote

/// What the gateway does for a phone that only a phone's connection can say: how to push to it, and that it was
/// the one who asked something.
struct PhoneHooks: Sendable {
  var registered: @Sendable (PhoneID, PushRegistration) async -> Void = { _, _ in }
  var asked: @Sendable (PhoneID, ConversationRef) async -> Void = { _, _ in }

  /// Runs a call from `caller`. `RegisterPush` is answered here, for a phone only; a message a phone sends is
  /// noted once the host has taken it.
  func run(_ name: String, body: Data, from caller: CallerID, on host: any LociModel.Host) async throws(HostError)
    -> Data
  {
    if name == RegisterPush.name {
      guard case .phone(let phone) = caller else {
        throw .invalidRequest("\(RegisterPush.name) is only taken from a phone")
      }
      let command = try WireCodec.decode(RegisterPush.self, from: body)
      await registered(phone, command.registration)
      return try WireCodec.replyBody(Done())
    }
    let reply = try await WireCodec.run(name, body: body, on: host)
    if name == SendMessage.name, case .phone(let phone) = caller,
      let message = try? WireCodec.decode(SendMessage.self, from: body)
    {
      await asked(phone, message.conversation)
    }
    return reply
  }
}
