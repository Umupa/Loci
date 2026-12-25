import LociModel
import LociStore

struct TranscriptWork: Sendable {
  let agent: any TranscriptAgent
  let parallelism: Int
  let identity: [String]
  let settings: TranslationSettings
  let cache: TranslationCache

  func prompt(
    _ kind: TranslationPrompt.Kind, language: String, glossary: String? = nil, previous: [String] = []
  ) -> TranslationPrompt {
    TranslationPrompt(
      kind: kind, language: language,
      instructions: kind == .article ? settings.articlePrompt : settings.transcriptPrompt,
      glossary: glossary, previous: previous)
  }

  func extractGlossary(from source: [String], kind: TranslationPrompt.Kind, language: String) async -> String? {
    guard settings.smart, !source.isEmpty else { return nil }
    return try? await agent.extractGlossary(from: source, kind: kind, into: language)
  }

  /// Resolves every cached translation for `input` in one bulk SQLite query without calling the LLM.
  func cached(_ input: [String], using prompt: TranslationPrompt) async -> [String: String] {
    await cache.cached(input, keyedBy: identity + prompt.cacheIdentity)
  }

  /// Persists partially streamed items before retrying/splitting remaining untranslated items.
  func cachePartial(_ pairs: [(String, String)], using prompt: TranslationPrompt) async {
    await cache.storePartial(pairs, keyedBy: identity + prompt.cacheIdentity)
  }

  func translate(
    _ input: [String], using prompt: TranslationPrompt, foreground: Bool = false,
    onItem: (@Sendable (Int, String) async -> Void)? = nil
  ) async throws(HostError) -> [String] {
    let key = identity + prompt.cacheIdentity
    return try await cache.translate(input, keyedBy: key, onItem: onItem) {
      missing, onMissingItem async throws(HostError) in
      try await agent.translate(missing, using: prompt, foreground: foreground, onItem: onMissingItem)
    }
  }
}
