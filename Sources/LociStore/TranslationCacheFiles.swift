import CryptoKit
import Foundation

public struct TranslationCacheKey: Hashable, Sendable {
  public let digest: String

  public init(_ components: [String]) {
    var hash = SHA256()
    for component in components {
      var size = UInt64(component.utf8.count).bigEndian
      withUnsafeBytes(of: &size) { hash.update(bufferPointer: $0) }
      hash.update(data: Data(component.utf8))
    }
    digest = hash.finalize().map { String(format: "%02x", $0) }.joined()
  }

  init(digest: String) {
    self.digest = digest
  }
}

extension Store {
  private var legacyTranslationCacheFolder: URL {
    root.appending(path: ".translation-cache", directoryHint: .isDirectory)
  }

  /// Location of the SQLite WAL database storing cached translations.
  public var translationCacheDatabaseURL: URL {
    root.appending(path: ".translation-cache.sqlite")
  }

  /// Opens a dedicated handle to the translation cache database with configurable byte limits.
  public func openTranslationCache(
    byteLimit: Int64 = TranslationCacheDatabase.defaultByteLimit,
    targetBytes: Int64 = TranslationCacheDatabase.defaultTargetBytes
  ) throws -> TranslationCacheDatabase {
    try TranslationCacheDatabase.open(at: translationCacheDatabaseURL, byteLimit: byteLimit, targetBytes: targetBytes)
  }

  public func cachedTranslation(for key: TranslationCacheKey) -> String? {
    cachedTranslations(for: [key])[key]
  }

  public func cachedTranslations(for keys: [TranslationCacheKey]) -> [TranslationCacheKey: String] {
    guard !keys.isEmpty,
      FileManager.default.fileExists(atPath: translationCacheDatabaseURL.path(percentEncoded: false)),
      let database = try? TranslationCachePoolStore.shared.open(at: translationCacheDatabaseURL)
    else { return [:] }
    return database.read(keys: keys)
  }

  public func cacheTranslations(_ translations: [TranslationCacheKey: String]) throws {
    guard !translations.isEmpty else { return }
    let database = try TranslationCachePoolStore.shared.open(at: translationCacheDatabaseURL)
    try database.write(translations)
  }

  public func translationCacheBytes() -> Int64 {
    guard FileManager.default.fileExists(atPath: translationCacheDatabaseURL.path(percentEncoded: false)),
      let database = try? TranslationCachePoolStore.shared.open(at: translationCacheDatabaseURL)
    else { return 0 }
    return database.bytes()
  }

  public func clearTranslationCache() throws {
    if FileManager.default.fileExists(atPath: translationCacheDatabaseURL.path(percentEncoded: false)) {
      let database = try TranslationCachePoolStore.shared.open(at: translationCacheDatabaseURL)
      try database.clear()
    }
    removeLegacyTranslationCacheFolder()
  }

  /// Removes the legacy `.translation-cache/*.txt` folder if it still exists on disk.
  public func removeLegacyTranslationCacheFolder() {
    do {
      try FileManager.default.removeItem(at: legacyTranslationCacheFolder)
    } catch let error as CocoaError where error.code == .fileNoSuchFile {
    } catch {
    }
  }
}
