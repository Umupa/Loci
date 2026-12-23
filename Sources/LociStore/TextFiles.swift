import Foundation
import LociModel

/// The files of articles and papers: `content.md` with its pictures under `images/`, and `content.pdf`.
extension Store {
  static let pdfFile = "content.pdf"
  static let imagesFolder = "images"

  /// Writes an article's text and its pictures, named as the text refers to them (`images/<name>`).
  public func saveArticle(_ markdown: String, images: [String: Data], of item: EntityID) throws {
    let folder = try itemFolder(item)
    for (name, data) in images {
      try write(data, to: folder.appending(path: Self.imagesFolder).appending(path: try Self.plainName(name)))
    }
    try write(Data(markdown.utf8), to: folder.appending(path: Self.contentFile))
  }

  /// Removes every file in the work folder whose name starts with `prefix`.
  public func removeWork(withPrefix prefix: String, of item: EntityID) throws {
    let folder = try itemFolder(item).appending(path: Self.workFolder, directoryHint: .isDirectory)
    guard let names = try? FileManager.default.contentsOfDirectory(atPath: folder.path(percentEncoded: false)) else {
      return
    }
    for name in names where name.hasPrefix(prefix) {
      try? FileManager.default.removeItem(at: folder.appending(path: name))
    }
  }

  /// Every saved article translation for `item`, across all languages.
  public func articleTranslations(of item: EntityID) throws -> [ArticleTranslation] {
    let folder = try itemFolder(item).appending(path: Self.translationsFolder, directoryHint: .isDirectory)
    guard let names = try? FileManager.default.contentsOfDirectory(atPath: folder.path(percentEncoded: false)) else {
      return []
    }
    return names.sorted().compactMap { name in
      guard name.hasSuffix(".json") else { return nil }
      return try? decodeJSON(ArticleTranslation.self, at: folder.appending(path: name))
    }
  }

  /// Puts `markdown` in place of an article's text, keeping its pictures and any migrated translations passed in.
  public func replaceArticleText(
    _ markdown: String, of item: EntityID, keepingTranslations kept: [ArticleTranslation] = []
  ) throws {
    let folder = try itemFolder(item)
    try write(Data(markdown.utf8), to: folder.appending(path: Self.contentFile))
    let translations = folder.appending(path: Self.translationsFolder, directoryHint: .isDirectory)
    if let existing = existing(translations) { try FileManager.default.removeItem(at: existing) }
    for translation in kept where !translation.passages.isEmpty {
      try save(translation, of: item)
    }
  }

  /// `nil` while the text is still being fetched.
  public func fetchedContent(of item: EntityID) throws -> String? {
    try existing(itemFolder(item).appending(path: Self.contentFile)).map(readText)
  }

  /// The article in `language`, as far as it has been translated; `nil` before any of it is.
  public func articleTranslation(of item: EntityID, into language: String) throws -> ArticleTranslation? {
    try existing(translationFile(of: item, language)).map { try decodeJSON(ArticleTranslation.self, at: $0) }
  }

  public func save(_ translation: ArticleTranslation, of item: EntityID) throws {
    try write(Formats.document(translation), to: translationFile(of: item, translation.language))
  }

  private func translationFile(of item: EntityID, _ language: String) throws -> URL {
    try itemFolder(item).appending(path: Self.translationsFolder, directoryHint: .isDirectory)
      .appending(path: "\(try Self.plainName(language)).json")
  }

  public func savePDF(_ data: Data, of item: EntityID) throws {
    try write(data, to: itemFolder(item).appending(path: Self.pdfFile))
  }

  public func pdf(of item: EntityID) throws -> Data {
    try read(itemFolder(item).appending(path: Self.pdfFile))
  }

  /// A picture of an article by the name the text uses for it. Only names inside `images/` are read.
  public func image(named name: String, of item: EntityID) throws -> Data {
    try read(itemFolder(item).appending(path: Self.imagesFolder).appending(path: try Self.plainName(name)))
  }

  static func plainName(_ name: String) throws -> String {
    guard !name.isEmpty, !name.contains("/"), !name.contains("\\"), name != ".", name != "..", !name.hasPrefix(".")
    else { throw StoreError.invalid(FileProblem(path: name, kind: .invalid, reason: "not a plain file name")) }
    return name
  }
}
