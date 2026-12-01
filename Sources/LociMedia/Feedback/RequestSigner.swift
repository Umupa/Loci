import CryptoKit
import Foundation

/// Signs requests to an S3-compatible store with AWS Signature Version 4, as Cloudflare R2 expects.
struct RequestSigner: Sendable {
  let accessKey: String
  let secretKey: String
  let region: String
  let service: String

  /// Adds `x-amz-date`, `x-amz-content-sha256` and `Authorization` to `request`, signing its host, every header
  /// already set on it, and the body whose SHA-256 is `payloadHash`.
  func sign(_ request: inout URLRequest, payloadHash: String, at date: Date) {
    guard let url = request.url, let host = url.host() else { return }
    let stamp = Self.stamp(date)
    request.setValue(stamp, forHTTPHeaderField: "x-amz-date")
    request.setValue(payloadHash, forHTTPHeaderField: "x-amz-content-sha256")
    var headers = ["host": url.port.map { "\(host):\($0)" } ?? host]
    for (name, value) in request.allHTTPHeaderFields ?? [:] {
      headers[name.lowercased()] = value.trimmingCharacters(in: .whitespaces)
    }
    let names = headers.keys.sorted()
    let signed = names.joined(separator: ";")
    let canonical = [
      request.httpMethod ?? "GET",
      url.path(percentEncoded: true).isEmpty ? "/" : url.path(percentEncoded: true),
      Self.canonicalQuery(url),
      names.map { "\($0):\(headers[$0] ?? "")\n" }.joined(),
      signed,
      payloadHash,
    ].joined(separator: "\n")
    let day = String(stamp.prefix(8))
    let scope = "\(day)/\(region)/\(service)/aws4_request"
    let toSign = ["AWS4-HMAC-SHA256", stamp, scope, Self.hex(SHA256.hash(data: Data(canonical.utf8)))]
      .joined(separator: "\n")
    var key = SymmetricKey(data: Data("AWS4\(secretKey)".utf8))
    for part in [day, region, service, "aws4_request"] {
      key = SymmetricKey(data: Data(HMAC<SHA256>.authenticationCode(for: Data(part.utf8), using: key)))
    }
    let signature = Self.hex(HMAC<SHA256>.authenticationCode(for: Data(toSign.utf8), using: key))
    request.setValue(
      "AWS4-HMAC-SHA256 Credential=\(accessKey)/\(scope), SignedHeaders=\(signed), Signature=\(signature)",
      forHTTPHeaderField: "Authorization")
  }

  static func payloadHash(_ body: Data) -> String {
    hex(SHA256.hash(data: body))
  }

  private static func canonicalQuery(_ url: URL) -> String {
    let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.percentEncodedQueryItems ?? []
    return items.map { "\($0.name)=\($0.value ?? "")" }.sorted().joined(separator: "&")
  }

  private static func stamp(_ date: Date) -> String {
    date.formatted(
      Date.VerbatimFormatStyle(
        format:
          "\(year: .defaultDigits)\(month: .twoDigits)\(day: .twoDigits)T\(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased))\(minute: .twoDigits)\(second: .twoDigits)Z",
        timeZone: .gmt, calendar: Calendar(identifier: .gregorian)))
  }

  private static func hex(_ bytes: some Sequence<UInt8>) -> String {
    bytes.map { String(format: "%02x", $0) }.joined()
  }
}
