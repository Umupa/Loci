import LociModel

/// How one JSON value became another, small when little changed: a conversation that grew by a few words
/// sends those words, not the conversation.
public indirect enum JSONDelta: Hashable, Codable, Sendable {
  case replace(JSONValue)
  /// Changed and added members, and the names of removed ones.
  case object(changed: [String: JSONDelta], removed: [String])
  /// The first `kept` elements stay, with `changed` applied by index; `appended` follows them.
  case array(kept: Int, changed: [Int: JSONDelta], appended: [JSONValue])
  /// The string grew at its end.
  case appendText(String)

  /// `nil` when the values are equal.
  public static func from(_ old: JSONValue, to new: JSONValue) -> JSONDelta? {
    switch (old, new) {
    case (.null, .null):
      return nil
    case (.bool(let before), .bool(let after)):
      return before == after ? nil : .replace(new)
    case (.integer(let before), .integer(let after)):
      return before == after ? nil : .replace(new)
    case (.number(let before), .number(let after)):
      return before == after ? nil : .replace(new)
    case (.string(let before), .string(let after)):
      if before == after { return nil }
      if after.hasPrefix(before) { return .appendText(String(after.dropFirst(before.count))) }
      return .replace(new)
    case (.object(let before), .object(let after)):
      var changed: [String: JSONDelta] = [:]
      for (key, value) in after {
        if let previous = before[key] {
          if let delta = from(previous, to: value) { changed[key] = delta }
        } else {
          changed[key] = .replace(value)
        }
      }
      var removed: [String] = []
      if before.count != after.count || !changed.isEmpty {
        for key in before.keys where after[key] == nil { removed.append(key) }
      }
      if changed.isEmpty, removed.isEmpty { return nil }
      removed.sort()
      return .object(changed: changed, removed: removed)
    case (.array(let before), .array(let after)):
      let kept = min(before.count, after.count)
      var changed: [Int: JSONDelta] = [:]
      for index in 0..<kept {
        if let delta = from(before[index], to: after[index]) { changed[index] = delta }
      }
      if kept == before.count, kept == after.count, changed.isEmpty { return nil }
      let appended = kept < after.count ? Array(after[kept...]) : []
      return .array(kept: kept, changed: changed, appended: appended)
    default:
      return .replace(new)
    }
  }

  /// The new value. A delta that does not fit the value it is applied to fails, which means the two sides
  /// disagree about the old value; the caller asks for the whole value again.
  public func apply(to old: JSONValue) throws(DeltaMismatch) -> JSONValue {
    switch (self, old) {
    case (.replace(let value), _):
      return value
    case (.object(let changed, let removed), .object(var members)):
      for key in removed { members[key] = nil }
      for (key, delta) in changed {
        members[key] = try delta.apply(to: members[key] ?? .null)
      }
      return .object(members)
    case (.array(let kept, let changed, let appended), .array(var result)):
      guard kept <= result.count else { throw DeltaMismatch() }
      if kept < result.count { result.removeLast(result.count - kept) }
      for (index, delta) in changed {
        guard result.indices.contains(index) else { throw DeltaMismatch() }
        result[index] = try delta.apply(to: result[index])
      }
      if !appended.isEmpty { result.append(contentsOf: appended) }
      return .array(result)
    case (.appendText(let suffix), .string(let text)):
      return .string(text + suffix)
    default:
      throw DeltaMismatch()
    }
  }
}

public struct DeltaMismatch: Error, Hashable, Sendable {}
