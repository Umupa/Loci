import Foundation
import LociModel

/// The R2 bucket feedback's screens go to, readable by anyone who has an address and writable with a key that
/// reaches no other bucket.
public struct FeedbackBucket: Sendable {
  public let settings: Settings
  private let network: any Network

  public init(settings: Settings, network: any Network) {
    self.settings = settings
    self.network = network
  }

  /// What `secrets/feedback-bucket.json` holds.
  public struct Settings: Codable, Hashable, Sendable {
    public let bucket: String
    /// The S3 endpoint of the account, without the bucket.
    public let endpoint: URL
    /// The public address the bucket is served at.
    public let publicOrigin: URL
    public let accessKeyId: String
    public let secretAccessKey: String

    public init(bucket: String, endpoint: URL, publicOrigin: URL, accessKeyId: String, secretAccessKey: String) {
      self.bucket = bucket
      self.endpoint = endpoint
      self.publicOrigin = publicOrigin
      self.accessKeyId = accessKeyId
      self.secretAccessKey = secretAccessKey
    }
  }

  /// Uploads a PNG under `name` and returns its public address.
  public func upload(png: Data, named name: String, at date: Date) async throws(FetchError) -> URL {
    var request = URLRequest(
      url: settings.endpoint.appending(path: settings.bucket).appending(path: name),
      cachePolicy: .reloadIgnoringLocalCacheData)
    request.httpMethod = "PUT"
    request.httpBody = png
    request.setValue("image/png", forHTTPHeaderField: "Content-Type")
    RequestSigner(accessKey: settings.accessKeyId, secretKey: settings.secretAccessKey, region: "auto", service: "s3")
      .sign(&request, payloadHash: RequestSigner.payloadHash(png), at: date)
    _ = try await network.data(for: request)
    return settings.publicOrigin.appending(path: name)
  }

  /// A name no one can guess: 128 random bits in hex.
  public static func name(using generator: inout some RandomNumberGenerator) -> String {
    (0..<16).map { _ in String(format: "%02x", UInt8.random(in: .min ... .max, using: &generator)) }.joined()
      + ".png"
  }
}
