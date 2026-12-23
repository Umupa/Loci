import Foundation
import Testing

@testable import LociModel

/// Everything that crosses the host protocol must survive the trip a remote host will give it.
struct HostCodingTests {
  static func roundTrips<Value: Codable>(_ value: Value) throws -> Bool {
    let encoder = JSONEncoder()
    encoder.outputFormatting = .sortedKeys
    let once = try encoder.encode(value)
    return try encoder.encode(JSONDecoder().decode(Value.self, from: once)) == once
  }

  /// For values whose encoding has no fixed order, such as sets.
  static func decodesEqual<Value: Codable & Equatable>(_ value: Value) throws -> Bool {
    try JSONDecoder().decode(Value.self, from: JSONEncoder().encode(value)) == value
  }

  @Test func everyCommandSurvivesJSON() throws {
    #expect(try Self.roundTrips(AddTextItem(fileName: "a.md", text: "# A\n")))
    #expect(try Self.roundTrips(DeleteItems([Fixture.item])))
    #expect(try Self.roundTrips(RestoreDeleted()))
    #expect(try Self.roundTrips(RenameItem(item: Fixture.item, title: "B")))
    #expect(try Self.roundTrips(SetCover(item: Fixture.item, upload: Upload(id: Fixture.id(2)))))
    #expect(try Self.roundTrips(ListItems()))
    #expect(try Self.roundTrips(ReadItemText(item: Fixture.item)))
    #expect(try Self.roundTrips(Search(text: "调度", limit: 10)))
    #expect(try Self.roundTrips(ReadReadingState(content: .item(Fixture.item))))
    #expect(
      try Self.roundTrips(
        SaveReadingPosition(content: .item(Fixture.item), position: .item(Fixture.item, .quote(TextQuote("打分"))))))
    #expect(try Self.roundTrips(MarkRead(content: .item(Fixture.item))))
    #expect(
      try Self.roundTrips(
        AddNote(locator: .item(Fixture.item, .quote(TextQuote("打分"))), excerpt: "打分", thought: "好")))
    #expect(try Self.roundTrips(SetNoteThought(content: .item(Fixture.item), note: Fixture.id(3), thought: "再看")))
    #expect(try Self.roundTrips(SetWholeThought(item: Fixture.item, thought: "拆得好")))
    #expect(try Self.roundTrips(SetWholeThought(item: Fixture.item, thought: nil)))
    #expect(try Self.roundTrips(DeleteNote(content: .item(Fixture.item), note: Fixture.id(3))))
    #expect(try Self.roundTrips(DataLocation()))
  }

  @Test func everyReplyAndFeedSurvivesJSON() throws {
    let item = try Item(id: Fixture.item, kind: .video(duration: .seconds(90)), title: "Talk")
    let problem = FileProblem(path: "library/x/item.json", kind: .invalid, reason: "bad", subject: .item(item.id))
    let health = Health(database: .failed("disk full"), readingStateLost: true, fileProblems: [problem])
    let hit = SearchHit(target: .note(Fixture.item, on: .item(Fixture.item)), field: .note, snippet: "…", locator: nil)

    #expect(try Self.roundTrips(ItemPage(item: item, text: nil)))
    #expect(try Self.roundTrips(health))
    #expect(try Self.roundTrips([hit]))
    #expect(try Self.roundTrips(Done()))
    #expect(try Self.roundTrips(Feed<[Item]>.unavailable(.invalidFile(problem))))
    #expect(try Self.roundTrips(Optional<ReadingState>.none))
    #expect(
      try Self.decodesEqual(
        Set<ContentChange>([.item(Fixture.item), .notes(.item(item.id)), .job(item.id), .media, .follows])))
    #expect(try Self.roundTrips(HostStartError.databaseFromNewerVersion(unknownMigrations: ["9 x"])))
  }

  @Test func commandAndSubscriptionNamesAreUnique() {
    let commands = Wire.commands.map(\.name)
    let subscriptions = Wire.subscriptions.map { $0.name }

    #expect(Set(commands).count == commands.count)
    #expect(Set(subscriptions).count == subscriptions.count)
  }

  @Test func eachSubscriptionListensOnlyToWhatItShows() {
    let other = Fixture.id(9)
    #expect(AllItems().isAffected(by: [.item(other)]))
    #expect(!AllItems().isAffected(by: [.media, .follows]))
    #expect(!OneItem(item: Fixture.item).isAffected(by: [.item(other), .notes(.item(Fixture.item))]))
    #expect(OneItem(item: other).isAffected(by: [.everything]))
    #expect(NotesOn(content: .item(Fixture.item)).isAffected(by: [.notes(.item(Fixture.item))]))
    #expect(!NotesOn(content: .item(Fixture.item)).isAffected(by: [.item(Fixture.item)]))
    #expect(AllFollows().isAffected(by: [.follows]))
    #expect(!AllFollows().isAffected(by: [.media]))
  }
}
