import Foundation
import LociModel
import Testing

@testable import LociStore

struct ChangeMapTests {
  static let item = Fixture.id(2)
  static let itemFolder = "library/borg-\(item)"

  static func changes(_ paths: [String], files: [String: EntityID] = [itemFolder: item]) -> Set<ContentChange> {
    var map = ChangeMap(folders: [:])
    return map.changes(at: paths) { files[$0] }
  }

  @Test func eachKindOfFileNamesWhatChanged() {
    let expected: [(String, Set<ContentChange>)] = [
      ("\(Self.itemFolder)/item.json", [.item(Self.item)]),
      ("\(Self.itemFolder)/content.md", [.item(Self.item)]),
      (Self.itemFolder, [.item(Self.item)]),
      ("\(Self.itemFolder)/translations/zh-Hans.json", [.translation(Self.item)]),
      ("\(Self.itemFolder)/cover.jpg", [.itemMedia(Self.item)]),
      ("\(Self.itemFolder)/media.mp4", [.itemMedia(Self.item), .media]),
      ("\(Self.itemFolder)/transcript.json", [.itemMedia(Self.item)]),
      ("\(Self.itemFolder)/outline.json", [.itemMedia(Self.item)]),
      ("\(Self.itemFolder)/keypoints.json", [.itemMedia(Self.item)]),
      ("\(Self.itemFolder)/chat.jsonl", [.chat(Self.item)]),
      ("\(Self.itemFolder)/content.pdf", [.itemMedia(Self.item)]),
      ("\(Self.itemFolder)/images/a.png", [.itemMedia(Self.item)]),
      ("notes/library/\(Self.item).jsonl", [.notes(.item(Self.item))]),
    ]
    for (path, change) in expected {
      #expect(Self.changes([path]) == change, "\(path)")
    }
  }

  @Test func filesTheStoreDoesNotReadAreIgnored() {
    #expect(
      Self.changes([
        "library/.DS_Store",
        "library/.work/tmp",
        "\(Self.itemFolder)/.DS_Store",
        "\(Self.itemFolder)/.work/media.mp4.part",
        "\(Self.itemFolder)/.work/tmp",
        "\(Self.itemFolder)/item.json.tmp",
        "library/stray-file",
        "notes/library/x.jsonl",
        "loci.sqlite",
        "library",
        "notes",
      ]).isEmpty)
  }

  @Test func theIDInsideTheFolderWinsOverItsName() {
    let other = Fixture.id(7)

    #expect(Self.changes(["\(Self.itemFolder)/item.json"], files: [Self.itemFolder: other]) == [.item(other)])
  }

  @Test func aFolderThatIsGoneIsNamedFromMemoryOrItsName() {
    var map = ChangeMap(folders: ["library/renamed": Self.item])

    #expect(map.changes(at: ["library/renamed"]) { _ in nil } == [.item(Self.item)])
    #expect(map.changes(at: [Self.itemFolder]) { _ in nil } == [.item(Self.item)])
  }

  @Test func aFolderThatCannotBeIdentifiedAsksForEverything() {
    #expect(Self.changes(["library/mystery/item.json"]) == [.everything])
  }

  @Test func aBatchBecomesOneSet() {
    #expect(
      Self.changes(["notes/library/\(Self.item).jsonl", "\(Self.itemFolder)/item.json", Self.itemFolder]) == [
        .notes(.item(Self.item)), .item(Self.item),
      ])
  }
}
