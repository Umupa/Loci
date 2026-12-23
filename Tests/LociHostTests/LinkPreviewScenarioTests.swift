import Foundation
import LociModel
import Testing

@testable import LociHost

struct LinkPreviewScenarioTests {
  @Test func aWebPictureIsFetchedThroughTheHostByItsAddress() async throws {
    try await withMediaHost { host, world in
      let picture = try #require(URL(string: "https://example.com/cover.jpg"))

      #expect(try await host.run(ReadWebPicture(url: picture)) == FakeNetwork.cover)
      #expect(world.network.requests == [picture])
    }
  }
}
