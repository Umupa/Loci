import Foundation

/// Any JSON value: what crosses to another Mac, what agent programs and MCP servers say, tool arguments and
/// schemas. Whole numbers are kept apart from the rest, so a value read and written again is the same.
public indirect enum JSONValue: Hashable, Sendable {
  case null
  case bool(Bool)
  case integer(Int64)
  case number(Double)
  case string(String)
  case array([JSONValue])
  case object([String: JSONValue])

  public subscript(key: String) -> JSONValue? {
    if case .object(let members) = self { members[key] } else { nil }
  }

  public var string: String? {
    if case .string(let value) = self { value } else { nil }
  }

  public var bool: Bool? {
    if case .bool(let value) = self { value } else { nil }
  }

  /// A whole number, written either way.
  public var int: Int? {
    switch self {
    case .integer(let value): Int(exactly: value)
    case .number(let value): Int(exactly: value.rounded()) == nil ? nil : Int(value.rounded())
    default: nil
    }
  }

  /// Any number, as a `Double`.
  public var number: Double? {
    switch self {
    case .integer(let value): Double(value)
    case .number(let value): value
    default: nil
    }
  }

  public var array: [JSONValue]? {
    if case .array(let values) = self { values } else { nil }
  }

  /// The JSON of an encodable value.
  public init(encoding value: some Encodable) throws {
    self = try JSONValue(decoding: JSONEncoder().encode(value))
  }

  /// Reads UTF-8 JSON bytes directly without throwing through Codable fallback branches.
  public init(decoding data: Data) throws {
    let object = try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
    self = try Self.fromJSONObject(object)
  }

  /// Reads JSON text; `nil` when it is not JSON.
  public init?(parsing text: String) {
    guard let value = try? JSONValue(decoding: Data(text.utf8)) else { return nil }
    self = value
  }

  public func decode<Value: Decodable>(_ type: Value.Type) throws -> Value {
    try JSONDecoder().decode(type, from: data())
  }

  /// Compact, keys sorted, so the same value is always the same bytes.
  public func data() throws -> Data {
    var bytes: [UInt8] = []
    bytes.reserveCapacity(64)
    try writeUTF8(into: &bytes)
    return Data(bytes)
  }

  /// `data()` as text; `null` for a value that cannot be written, which none can.
  public var text: String {
    (try? data()).map { String(decoding: $0, as: UTF8.self) } ?? "null"
  }

  private static func fromJSONObject(_ object: Any) throws -> JSONValue {
    if object is NSNull { return .null }
    if let string = object as? String { return .string(string) }
    if let number = object as? NSNumber {
      if CFGetTypeID(number) == CFBooleanGetTypeID() { return .bool(number.boolValue) }
      if !CFNumberIsFloatType(number) {
        if number.objCType.pointee == 81, number.uint64Value > UInt64(Int64.max) {
          return .number(number.doubleValue)
        }
        return .integer(number.int64Value)
      }
      return .number(number.doubleValue)
    }
    if let array = object as? [Any] {
      var result: [JSONValue] = []
      result.reserveCapacity(array.count)
      for element in array { result.append(try fromJSONObject(element)) }
      return .array(result)
    }
    if let dictionary = object as? [String: Any] {
      var result: [String: JSONValue] = Dictionary(minimumCapacity: dictionary.count)
      for (key, value) in dictionary { result[key] = try fromJSONObject(value) }
      return .object(result)
    }
    throw DecodingError.dataCorrupted(
      DecodingError.Context(codingPath: [], debugDescription: "Unsupported JSON value"))
  }

  private func writeUTF8(into bytes: inout [UInt8]) throws {
    switch self {
    case .null:
      bytes.append(contentsOf: [0x6E, 0x75, 0x6C, 0x6C])
    case .bool(true):
      bytes.append(contentsOf: [0x74, 0x72, 0x75, 0x65])
    case .bool(false):
      bytes.append(contentsOf: [0x66, 0x61, 0x6C, 0x73, 0x65])
    case .integer(let value):
      bytes.append(contentsOf: String(value).utf8)
    case .number(let value):
      guard value.isFinite else {
        throw EncodingError.invalidValue(
          value, EncodingError.Context(codingPath: [], debugDescription: "Non-finite JSON number"))
      }
      bytes.append(contentsOf: String(value).utf8)
    case .string(let value):
      Self.writeEscaped(value, into: &bytes)
    case .array(let values):
      bytes.append(0x5B)
      for index in values.indices {
        if index > 0 { bytes.append(0x2C) }
        try values[index].writeUTF8(into: &bytes)
      }
      bytes.append(0x5D)
    case .object(let members):
      bytes.append(0x7B)
      let keys = members.keys.sorted()
      for index in keys.indices {
        if index > 0 { bytes.append(0x2C) }
        let key = keys[index]
        Self.writeEscaped(key, into: &bytes)
        bytes.append(0x3A)
        if let value = members[key] { try value.writeUTF8(into: &bytes) }
      }
      bytes.append(0x7D)
    }
  }

  private static func writeEscaped(_ string: String, into bytes: inout [UInt8]) {
    bytes.append(0x22)
    let utf8 = string.utf8
    var start = utf8.startIndex
    var index = start
    while index < utf8.endIndex {
      let byte = utf8[index]
      if byte == 0x22 || byte == 0x5C || byte < 0x20 {
        if start < index { bytes.append(contentsOf: utf8[start..<index]) }
        switch byte {
        case 0x22: bytes.append(contentsOf: [0x5C, 0x22])
        case 0x5C: bytes.append(contentsOf: [0x5C, 0x5C])
        case 0x08: bytes.append(contentsOf: [0x5C, 0x62])
        case 0x0C: bytes.append(contentsOf: [0x5C, 0x66])
        case 0x0A: bytes.append(contentsOf: [0x5C, 0x6E])
        case 0x0D: bytes.append(contentsOf: [0x5C, 0x72])
        case 0x09: bytes.append(contentsOf: [0x5C, 0x74])
        default:
          let hex: [UInt8] = [
            0x30, 0x31, 0x32, 0x33, 0x34, 0x35, 0x36, 0x37, 0x38, 0x39, 0x61, 0x62, 0x63, 0x64, 0x65, 0x66,
          ]
          bytes.append(contentsOf: [0x5C, 0x75, 0x30, 0x30, hex[Int(byte >> 4)], hex[Int(byte & 0x0F)]])
        }
        utf8.formIndex(after: &index)
        start = index
      } else {
        utf8.formIndex(after: &index)
      }
    }
    if start < utf8.endIndex { bytes.append(contentsOf: utf8[start..<utf8.endIndex]) }
    bytes.append(0x22)
  }
}

extension JSONValue: Codable {
  public init(from decoder: any Decoder) throws {
    let container = try decoder.singleValueContainer()
    if container.decodeNil() {
      self = .null
    } else if let value = try? container.decode(Bool.self) {
      self = .bool(value)
    } else if let value = try? container.decode(Int64.self) {
      self = .integer(value)
    } else if let value = try? container.decode(Double.self) {
      self = .number(value)
    } else if let value = try? container.decode(String.self) {
      self = .string(value)
    } else if let value = try? container.decode([JSONValue].self) {
      self = .array(value)
    } else {
      self = .object(try container.decode([String: JSONValue].self))
    }
  }

  public func encode(to encoder: any Encoder) throws {
    var container = encoder.singleValueContainer()
    switch self {
    case .null: try container.encodeNil()
    case .bool(let value): try container.encode(value)
    case .integer(let value): try container.encode(value)
    case .number(let value): try container.encode(value)
    case .string(let value): try container.encode(value)
    case .array(let values): try container.encode(values)
    case .object(let members): try container.encode(members)
    }
  }
}
