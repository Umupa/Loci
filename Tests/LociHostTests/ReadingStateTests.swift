import Foundation
import LociModel
import Testing

@testable import LociHost

struct ReadingStateTests {
  @Test func readAllReadingStatesAndAllReadingStatesSubscriptionTrackSingleItemUpdates() async throws {
    try await withHost { host, _, _ in
      let first = try await host.run(AddTextItem(fileName: "one.md", text: "# One\n\nalpha beta\n"))
      let second = try await host.run(AddTextItem(fileName: "two.md", text: "# Two\n\ngamma delta\n"))

      #expect(try await host.run(ReadAllReadingStates()).isEmpty)

      let feed = host.subscribe(AllReadingStates())
      let initial = await value(feed) { $0.isEmpty }
      #expect(initial != nil)

      let locator = Locator("loci://library/\(first.id)#quote=alpha")!
      _ = try await host.run(SaveReadingPosition(content: .item(first.id), position: locator))

      let afterPosition = await value(feed) { $0[first.id]?.position == locator }
      #expect(afterPosition?[first.id]?.finished == false)
      #expect(afterPosition?[second.id] == nil)

      _ = try await host.run(MarkRead(content: .item(second.id)))

      let afterFinished = await value(feed) { $0[second.id]?.finished == true }
      #expect(afterFinished?.count == 2)
      #expect(afterFinished?[first.id]?.position == locator)
      #expect(try await host.run(ReadAllReadingStates()) == afterFinished)
    }
  }
}
