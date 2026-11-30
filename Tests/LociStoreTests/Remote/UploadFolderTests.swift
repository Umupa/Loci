import Foundation
import LociModel
import LociStore
import Testing

struct UploadFolderTests {
  @Test func anUploadArrivesInPiecesUnderItsOwnName() throws {
    let root = FileManager.default.temporaryDirectory.appending(path: "loci-uploads-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: root) }
    let upload = try UploadFolder(root: root).receiveUpload(named: "../talk.mov", id: EntityID())
    try upload.append(Data("abc".utf8))
    try upload.append(Data("def".utf8))
    let file = try upload.finish()

    #expect(file.lastPathComponent == "talk.mov")
    #expect(try Data(contentsOf: file) == Data("abcdef".utf8))
  }

  @Test func clearingRemovesEveryReceivedFile() throws {
    let root = FileManager.default.temporaryDirectory.appending(path: "loci-uploads-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: root) }
    let folder = UploadFolder(root: root)
    let file = try folder.receiveUpload(named: "notes.pdf", id: EntityID()).finish()
    try folder.clearUploads()

    #expect(!FileManager.default.fileExists(atPath: file.path(percentEncoded: false)))
  }
}
