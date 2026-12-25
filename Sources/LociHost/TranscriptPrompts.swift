import Foundation
import LociModel

/// What the transcript agent is asked.
enum TranscriptPrompts {
  static func outline(of segments: [Transcript.Segment], title: String, piece: Int, of pieces: Int) -> String {
    let from = seconds(segments.first?.start ?? .zero)
    let to = seconds(segments.last?.end ?? .zero)
    let part = pieces > 1 ? " This is part \(piece) of \(pieces), from \(from) to \(to) seconds." : ""
    let lines = segments.map { "[\(seconds($0.start))-\(seconds($0.end))] \($0.text)" }.joined(separator: "\n")
    return """
      Below is the transcript of "\(title)", one sentence per line with its start and end in seconds.\(part)

      Split it into chapters where the topic changes: each starts at a sentence's start time, between \
      \(from) and \(to), in time order, with a short title in the transcript's own language.

      Return only one JSON object, no prose around it: {"chapters": [{"start": 0.0, "title": "…"}]}

      The transcript:
      \(lines)
      """
  }

  static func seconds(_ duration: Duration) -> String {
    String(format: "%.1f", duration.inSeconds)
  }

  static func json(_ value: some Encodable) -> String {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.withoutEscapingSlashes]
    return (try? encoder.encode(value)).map { String(decoding: $0, as: UTF8.self) } ?? "{}"
  }
}

/// Why an agent's answer cannot be used, in words that go into the error when asking again did not help.
struct TranscriptAnswerError: Error {
  let reason: String

  init(_ reason: String) {
    self.reason = reason
  }
}

/// Reads and checks the transcript agent's answers across compact `<<<k>>>` markers, NDJSON, and JSON envelopes.
enum TranscriptAnswers {
  struct MarkerSpan {
    let index: Int
    let markerStart: String.Index
    let contentStart: String.Index
  }

  private struct IndexedItem: Decodable {
    let i: Int
    let t: String
  }

  private struct IndexedReply: Decodable {
    let items: [IndexedItem]
  }

  private struct LinesReply: Decodable {
    let lines: [String]
  }

  static func findMarkers(in text: String, count: Int) -> [MarkerSpan] {
    guard text.contains("<<<") else { return [] }
    var spans: [MarkerSpan] = []
    var search = text.startIndex
    while let open = text.range(of: "<<<", range: search..<text.endIndex) {
      var lineStart = open.lowerBound
      var validLinePrefix = true
      while lineStart > text.startIndex {
        let prev = text.index(before: lineStart)
        if text[prev] == "\n" || text[prev] == "\r" { break }
        if text[prev] != " " && text[prev] != "\t" {
          validLinePrefix = false
          break
        }
        lineStart = prev
      }
      let digitsStart = open.upperBound
      var digitsEnd = digitsStart
      while digitsEnd < text.endIndex, text[digitsEnd].isNumber {
        digitsEnd = text.index(after: digitsEnd)
      }
      if validLinePrefix, digitsEnd > digitsStart, text[digitsEnd...].hasPrefix(">>>"),
        let number = Int(text[digitsStart..<digitsEnd]), (1...count).contains(number)
      {
        var content = text.index(digitsEnd, offsetBy: 3)
        while content < text.endIndex, text[content] == " " || text[content] == "\t" {
          content = text.index(after: content)
        }
        if content < text.endIndex, text[content] == "\r" { content = text.index(after: content) }
        if content < text.endIndex, text[content] == "\n" { content = text.index(after: content) }
        spans.append(MarkerSpan(index: number - 1, markerStart: lineStart, contentStart: content))
        search = content
      } else {
        search = open.upperBound
      }
    }
    return spans
  }

  static func cleanMarkerText(_ raw: String, stripTrailingFence: Bool = false) -> String? {
    var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    if stripTrailingFence, trimmed.hasSuffix("```") {
      let withoutFence = trimmed.dropLast(3).trimmingCharacters(in: .whitespacesAndNewlines)
      let fenceCount = withoutFence.components(separatedBy: "```").count - 1
      if fenceCount.isMultiple(of: 2) {
        trimmed = withoutFence
      }
    }
    return trimmed.isEmpty ? nil : trimmed
  }

  /// Parses one NDJSON line of the form `{"i": 1, "t": "..."}`, returning 0-based index and trimmed text.
  static func indexedLine(from line: String, count: Int) -> (index: Int, text: String)? {
    let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
    guard trimmed.hasPrefix("{"), trimmed.hasSuffix("}"),
      let item = try? JSONDecoder().decode(IndexedItem.self, from: Data(trimmed.utf8))
    else { return nil }
    let text = item.t.trimmingCharacters(in: .whitespacesAndNewlines)
    let zeroBased = item.i - 1
    guard (0..<count).contains(zeroBased), !text.isEmpty else { return nil }
    return (zeroBased, text)
  }

  /// Extracts whatever valid indexed items are present in `reply` (`<<<k>>>`, `{"items":[...]}`, or NDJSON lines)
  /// so callers can selectively retry only missing indices rather than discarding the entire batch.
  static func partialIndexedLines(in reply: String, count: Int) -> [Int: String]? {
    let markers = findMarkers(in: reply, count: count)
    if !markers.isEmpty {
      var mapped: [Int: String] = [:]
      for pos in markers.indices {
        let current = markers[pos]
        let end = pos + 1 < markers.count ? markers[pos + 1].markerStart : reply.endIndex
        let slice = String(reply[current.contentStart..<end])
        if let cleaned = cleanMarkerText(slice, stripTrailingFence: pos + 1 == markers.count),
          mapped[current.index] == nil
        {
          mapped[current.index] = cleaned
        }
      }
      if !mapped.isEmpty { return mapped }
    }
    if let parsed = try? decode(IndexedReply.self, from: reply) {
      var mapped: [Int: String] = [:]
      for item in parsed.items {
        let zeroBased = item.i - 1
        let text = item.t.trimmingCharacters(in: .whitespacesAndNewlines)
        if (0..<count).contains(zeroBased), !text.isEmpty {
          mapped[zeroBased] = text
        }
      }
      if !mapped.isEmpty { return mapped }
    }
    var ndjson: [Int: String] = [:]
    for rawLine in reply.split(whereSeparator: \.isNewline) {
      if let entry = indexedLine(from: String(rawLine), count: count) {
        ndjson[entry.index] = entry.text
      }
    }
    return ndjson.isEmpty ? nil : ndjson
  }

  /// The translated lines, exactly `count` of them, none empty. Accepts `<<<1>>>` markers,
  /// `{"lines":[...]}`, `{"items":[{"i":1,"t":"..."}]}`, or NDJSON `{"i":1,"t":"..."}` lines.
  static func lines(in reply: String, count: Int) throws(TranscriptAnswerError) -> [String] {
    if let mapped = partialIndexedLines(in: reply, count: count) {
      if mapped.count == count {
        return (0..<count).compactMap { mapped[$0] }
      }
      throw TranscriptAnswerError("\(mapped.count) lines came back for \(count)")
    }
    let lines = try decode(LinesReply.self, from: reply).lines.map {
      $0.trimmingCharacters(in: .whitespacesAndNewlines)
    }
    guard lines.count == count else {
      throw TranscriptAnswerError("\(lines.count) lines came back for \(count)")
    }
    guard !lines.contains(where: \.isEmpty) else { throw TranscriptAnswerError("a line came back empty") }
    return lines
  }

  static func isUntranslated(_ line: String, source: String) -> Bool {
    guard source.count >= shortestTelling else { return false }
    func words(_ text: String) -> String { text.lowercased().filter { $0.isLetter || $0.isNumber } }
    return words(line) == words(source)
  }

  /// Which of `lines` are the source sent back instead of its translation, whatever became of its punctuation.
  static func untranslated(_ lines: [Int: String], of source: [String]) -> Set<Int> {
    Set(
      lines.filter { index, line in
        source.indices.contains(index) && isUntranslated(line, source: source[index])
      }.keys)
  }

  /// Whether so few lines came back untranslated, after asking twice, that the model must mean it.
  static func meansIt(_ untranslated: Set<Int>, of count: Int) -> Bool {
    untranslated.count == 1 || untranslated.count * 5 <= count
  }

  private static let shortestTelling = 40

  /// Chapters in order within the piece, from `start` to `end`, allowing 1s slack on both boundaries.
  static func outline(in reply: String, from start: Duration, to end: Duration) throws(TranscriptAnswerError)
    -> Outline
  {
    struct Chapter: Decodable {
      let start: Double
      let title: String
    }
    struct Answer: Decodable {
      let chapters: [Chapter]
    }
    let answer = try decode(Answer.self, from: reply)
    let slack = Duration.seconds(1)
    do {
      var parsed: [Outline.Chapter] = []
      for chapter in answer.chapters {
        let at = try time(chapter.start)
        guard at >= start - slack, at <= end + slack else {
          throw TranscriptAnswerError("a chapter starts at \(chapter.start)s, outside this part")
        }
        let clamped = min(max(at, .zero), end)
        parsed.append(try Outline.Chapter(start: clamped, title: chapter.title))
      }
      parsed.sort { $0.start < $1.start }
      var deduped: [Outline.Chapter] = []
      for chapter in parsed {
        if let last = deduped.last, last.start == chapter.start || last.title == chapter.title { continue }
        deduped.append(chapter)
      }
      return try Outline(chapters: deduped)
    } catch let error as TranscriptAnswerError {
      throw error
    } catch {
      throw TranscriptAnswerError("\(error)")
    }
  }

  /// The JSON object in a reply, which may have words or a code fence around it.
  static func decode<Value: Decodable>(_ type: Value.Type, from reply: String) throws(TranscriptAnswerError)
    -> Value
  {
    if let fenced = fencedJSON(in: reply), let decoded = try? JSONDecoder().decode(type, from: Data(fenced.utf8)) {
      return decoded
    }
    guard let open = reply.firstIndex(of: "{"), let close = reply.lastIndex(of: "}"), open < close else {
      throw TranscriptAnswerError("the answer has no JSON object in it")
    }
    if let decoded = try? JSONDecoder().decode(type, from: Data(reply[open...close].utf8)) {
      return decoded
    }
    if let lastOpen = reply[..<close].lastIndex(of: "{"),
      let decoded = try? JSONDecoder().decode(type, from: Data(reply[lastOpen...close].utf8))
    {
      return decoded
    }
    throw TranscriptAnswerError("the JSON is not in the asked shape")
  }

  private static func fencedJSON(in reply: String) -> String? {
    guard let start = reply.range(of: "```json") ?? reply.range(of: "```") else { return nil }
    guard let lineEnd = reply[start.upperBound...].firstIndex(of: "\n") else { return nil }
    let bodyStart = reply.index(after: lineEnd)
    guard let close = reply[bodyStart...].range(of: "```") else { return nil }
    let candidate = reply[bodyStart..<close.lowerBound].trimmingCharacters(in: .whitespacesAndNewlines)
    return candidate.hasPrefix("{") && candidate.hasSuffix("}") ? candidate : nil
  }

  static func time(_ seconds: Double) throws(TranscriptAnswerError) -> Duration {
    guard seconds.isFinite, let milliseconds = Int(exactly: (seconds * 1000).rounded()) else {
      throw TranscriptAnswerError("a timestamp is outside the supported range")
    }
    return .milliseconds(milliseconds)
  }
}

extension Duration {
  var inSeconds: Double {
    Double(components.seconds) + Double(components.attoseconds) / 1e18
  }
}
