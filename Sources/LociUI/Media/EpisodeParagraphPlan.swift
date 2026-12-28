import LociModel
import LociReaderKit

/// Incremental per-paragraph preparation cache so streaming sentence translations and playback ticks avoid
/// re-grouping all segments or rebuilding untouched paragraphs.
@MainActor
final class EpisodeParagraphPlan {
  private struct ParagraphKey: Equatable {
    let mode: SubtitleMode
    let lineTranslations: [String?]
    let noted: Set<Int>
  }

  private var cachedSegments: [Transcript.Segment] = []
  private var cachedChapters: [Outline.Chapter] = []
  private var paragraphs: [TranscriptParagraph] = []
  private var cachedNotes: [Note] = []
  private var allNoted: Set<Int> = []
  private var built: [Int: (key: ParagraphKey, entry: EpisodeTranscript.PreparedParagraph)] = [:]

  func prepare(
    transcript: ReadableTranscript, chapters: [Outline.Chapter], mode: SubtitleMode, notes: [Note]
  ) -> [EpisodeTranscript.PreparedParagraph] {
    let segmentsChanged = cachedSegments != transcript.segments
    if segmentsChanged || cachedChapters != chapters {
      cachedSegments = transcript.segments
      cachedChapters = chapters
      paragraphs = TranscriptParagraph.of(transcript.segments, chapters: chapters)
      built.removeAll(keepingCapacity: true)
    }
    if segmentsChanged || cachedNotes != notes {
      cachedNotes = notes
      var found: Set<Int> = []
      if !notes.isEmpty {
        for (index, segment) in transcript.segments.enumerated() where notes.contains(where: { $0.covers(segment) }) {
          found.insert(index)
        }
      }
      allNoted = found
    }

    var results: [EpisodeTranscript.PreparedParagraph] = []
    results.reserveCapacity(paragraphs.count)
    for paragraph in paragraphs {
      let lineTranslations = mode == .original ? [] : paragraph.sentences.map { transcript.translated($0) }
      let paragraphNoted = allNoted.isEmpty ? [] : Set(paragraph.sentences.filter { allNoted.contains($0) })
      let key = ParagraphKey(mode: mode, lineTranslations: lineTranslations, noted: paragraphNoted)
      if let hit = built[paragraph.id], hit.key == key {
        results.append(hit.entry)
      } else {
        let sentences = paragraph.sentences.map { index in
          let text =
            mode == .translation
            ? transcript.translated(index) ?? transcript.segments[index].text
            : transcript.segments[index].text
          return (index: index, text: text)
        }
        let translation = mode == .both ? paragraph.translation(in: transcript) : nil
        let entry = EpisodeTranscript.PreparedParagraph(
          paragraph: paragraph, sentences: sentences, translation: translation, noted: paragraphNoted)
        built[paragraph.id] = (key, entry)
        results.append(entry)
      }
    }
    return results
  }
}
