import Foundation
import LociModel
import Synchronization
import Testing

@testable import LociMedia

struct FeedbackSendingTests {
  @Test func aSignedRequestMatchesAmazonsOwnExample() {
    var request = URLRequest(url: URL(string: "https://examplebucket.s3.amazonaws.com/test.txt")!)
    request.setValue("bytes=0-9", forHTTPHeaderField: "Range")
    RequestSigner(
      accessKey: "AKIAIOSFODNN7EXAMPLE", secretKey: "wJalrXUtnFEMI/K7MDENG/bPxRfiCYEXAMPLEKEY", region: "us-east-1",
      service: "s3"
    )
    .sign(&request, payloadHash: RequestSigner.payloadHash(Data()), at: Date(timeIntervalSince1970: 1_369_353_600))
    #expect(
      request.value(forHTTPHeaderField: "Authorization")
        == "AWS4-HMAC-SHA256 Credential=AKIAIOSFODNN7EXAMPLE/20130524/us-east-1/s3/aws4_request, "
        + "SignedHeaders=host;range;x-amz-content-sha256;x-amz-date, "
        + "Signature=f0e8bdb87c964420e857bd35b5d6ed310bd44f0170aba48dd91039c6036bdb41")
  }

  @Test func aScreenIsPutIntoTheBucketAndServedFromItsPublicAddress() async throws {
    let network = Recorder(answer: Data())
    let bucket = FeedbackBucket(settings: .sample, network: network)
    let address = try await bucket.upload(png: Data("PNG".utf8), named: "abc.png", at: .now)
    let sent = try #require(network.sent.first)
    #expect(address == URL(string: "https://fb.example.com/abc.png"))
    #expect(sent.url == URL(string: "https://account.r2.example.com/loci-feedback/abc.png"))
    #expect(sent.httpMethod == "PUT")
    #expect(sent.httpBody == Data("PNG".utf8))
    #expect(sent.value(forHTTPHeaderField: "Authorization")?.contains("Credential=key-id/") == true)
  }

  @Test func screenNamesAre128RandomBits() {
    var generator = SystemRandomNumberGenerator()
    let name = FeedbackBucket.name(using: &generator)
    #expect(name.count == 32 + 4)
    #expect(name.hasSuffix(".png"))
    #expect(name != FeedbackBucket.name(using: &generator))
  }

  @Test func anIssueIsOpenedWithTheTokenAndItsPageReturned() async throws {
    let network = Recorder(answer: Data(#"{"html_url":"https://github.com/o/r/issues/7"}"#.utf8))
    let page = try await IssueTracker(network: network, repository: "o/r").open(
      title: "Sidebar jumps", body: "body", labels: ["feedback"], token: "t0k")
    let sent = try #require(network.sent.first)
    #expect(page == URL(string: "https://github.com/o/r/issues/7"))
    #expect(sent.url == URL(string: "https://api.github.com/repos/o/r/issues"))
    #expect(sent.value(forHTTPHeaderField: "Authorization") == "Bearer t0k")
    let opened = try JSONDecoder().decode([String: Field].self, from: try #require(sent.httpBody))
    #expect(opened["title"] == .text("Sidebar jumps"))
    #expect(opened["labels"] == .list(["feedback"]))
  }
}

private enum Field: Decodable, Equatable {
  case text(String)
  case list([String])

  init(from decoder: any Decoder) throws {
    let container = try decoder.singleValueContainer()
    if let text = try? container.decode(String.self) {
      self = .text(text)
    } else {
      self = .list(try container.decode([String].self))
    }
  }
}

extension FeedbackBucket.Settings {
  static let sample = FeedbackBucket.Settings(
    bucket: "loci-feedback", endpoint: URL(string: "https://account.r2.example.com")!,
    publicOrigin: URL(string: "https://fb.example.com")!, accessKeyId: "key-id", secretAccessKey: "secret")
}

/// Answers every request the same and keeps what was sent.
private final class Recorder: Network {
  private let answer: Data
  private let requests = Mutex<[URLRequest]>([])

  init(answer: Data) {
    self.answer = answer
  }

  var sent: [URLRequest] { requests.withLock { $0 } }

  func data(for request: URLRequest) async throws(FetchError) -> (Data, HTTPURLResponse) {
    requests.withLock { $0.append(request) }
    guard let url = request.url,
      let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)
    else { throw FetchError(reason: "no address") }
    return (answer, response)
  }

  func download(_ request: URLRequest, progress: @escaping @Sendable (Fraction?) -> Void) async throws(FetchError)
    -> URL
  {
    throw FetchError(reason: "no downloads here")
  }
}
