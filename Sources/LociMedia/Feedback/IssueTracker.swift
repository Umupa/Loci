import Foundation
import LociModel

/// Opens issues in a GitHub repository with a token, such as the one `gh` is signed in with.
public struct IssueTracker: Sendable {
  /// Loci's own repository.
  public static let loci = "Umupa/Loci"

  private let network: any Network
  private let repository: String

  public init(network: any Network, repository: String = Self.loci) {
    self.network = network
    self.repository = repository
  }

  /// Opens an issue and returns its page.
  public func open(title: String, body: String, labels: [String], token: String) async throws(FetchError) -> URL {
    guard let address = URL(string: "https://api.github.com/repos/\(repository)/issues") else {
      throw FetchError(reason: "\(repository) is not a repository")
    }
    var request = URLRequest(url: address)
    request.httpMethod = "POST"
    request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
    request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
    request.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    do {
      request.httpBody = try JSONEncoder().encode(Opening(title: title, body: body, labels: labels))
    } catch {
      throw FetchError(reason: "the issue could not be written: \(error.localizedDescription)")
    }
    let (data, _) = try await network.data(for: request)
    guard let opened = try? JSONDecoder().decode(Opened.self, from: data) else {
      throw FetchError(reason: "GitHub did not say where the issue is")
    }
    return opened.page
  }

  private struct Opening: Encodable {
    let title: String
    let body: String
    let labels: [String]
  }

  private struct Opened: Decodable {
    let page: URL

    enum CodingKeys: String, CodingKey {
      case page = "html_url"
    }
  }
}
