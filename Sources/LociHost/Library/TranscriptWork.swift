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

  func translate(
    _ input: [String], using prompt: TranslationPrompt, foreground: Bool = false,
    onItem: (@Sendable (Int, String) async -> Void)? = nil
  ) async throws(HostError) -> [String] {
    if let onItem, foreground {
      let key = identity + prompt.cacheIdentity
      return try await cache.translate(input, keyedBy: key) { missing async throws(HostError) in
        try await agent.translate(missing, using: prompt, foreground: true, onItem: onItem)
      }
    }
    return try await cache.translate(input, keyedBy: identity + prompt.cacheIdentity) { batch async throws(HostError) in
      try await agent.translate(batch, using: prompt, foreground: foreground, onItem: nil)
    }
  }
}
