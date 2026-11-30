import Foundation
import LociModel

/// Commands and subscriptions to and from the bytes of a session, the same at both ends. A reply of type `Data` travels as the
/// bytes themselves; everything else as JSON with sorted keys, so equal requests are equal bytes.
public enum WireCodec {
  public static func encode(_ value: some Encodable) throws(HostError) -> Data {
    let encoder = JSONEncoder()
    encoder.outputFormatting = .sortedKeys
    do {
      return try encoder.encode(value)
    } catch {
      throw .invalidRequest("cannot encode \(type(of: value)): \(error)")
    }
  }

  public static func decode<Value: Decodable>(_ type: Value.Type, from data: Data) throws(HostError) -> Value {
    do {
      return try JSONDecoder().decode(type, from: data)
    } catch {
      throw .invalidRequest("cannot decode \(type): \(error)")
    }
  }

  public static func replyBody<Reply: Encodable>(_ reply: Reply) throws(HostError) -> Data {
    if let bytes = reply as? Data { return bytes }
    return try encode(reply)
  }

  public static func reply<Reply: Decodable>(_ type: Reply.Type, from body: Data) throws(HostError) -> Reply {
    if let bytes = body as? Reply, Reply.self == Data.self { return bytes }
    return try decode(type, from: body)
  }

  /// What a Mac answers for a command it does not know. Every Loci so far has answered with these words, so a
  /// newer Mac can tell that the other one is older.
  public static func unknown(_ name: String) -> String {
    "\(name) cannot be used from another Mac"
  }

  /// What a Mac answers for a subscription it does not know, in the words every Loci so far has used.
  public static func unfollowable(_ name: String) -> String {
    "\(name) cannot be followed from another Mac"
  }

  /// The error the other Mac answered a command or a subscription with, as this Mac reports it: a Mac too
  /// old to know it is `olderMac` rather than a request that sounds malformed.
  public static func answered(_ error: HostError, to name: String) -> HostError {
    error == .invalidRequest(unknown(name)) || error == .invalidRequest(unfollowable(name)) ? .olderMac : error
  }
}
