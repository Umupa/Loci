import Foundation
import LociModel

/// Reads and checks the key points in an agent's answer with tolerant truncation, overlap clamping,
/// and short integer candidate ID matching.
enum KeyPointAnswers {
  private struct Point: Decodable {
    let id: Int?
    let start: Double?
    let end: Double?
    let passage: Int?
    let title: String
    let reason: String
  }

  private struct Answer: Decodable {
    let keyPoints: [Point]
  }

  /// Key points within units `range` of `units`, truncating excess items to `count.upperBound`, clamping minor
  /// timestamp overlaps, and matching candidates by `id` (or place fallback) when `among` is provided.
  static func points(
    in reply: String, of units: KeyPointUnits, within range: Range<Int>, count: ClosedRange<Int>,
    among: [KeyPoint]? = nil
  ) throws(TranscriptAnswerError) -> [KeyPoint] {
    let answer = try TranscriptAnswers.decode(Answer.self, from: reply)
    guard answer.keyPoints.count >= count.lowerBound else {
      throw TranscriptAnswerError(
        "\(answer.keyPoints.count) key points came back for \(count.lowerBound)…\(count.upperBound)")
    }
    var points: [KeyPoint] = []
    for point in answer.keyPoints {
      let place: KeyPoint.Place
      if let among, let candidateID = point.id {
        guard (1...among.count).contains(candidateID) else {
          throw TranscriptAnswerError("a key point is not one of the candidates")
        }
        place = among[candidateID - 1].place
      } else {
        var resolved = try self.place(of: point, in: units, within: range)
        if let among {
          guard let match = among.first(where: { same($0.place, resolved) }) else {
            throw TranscriptAnswerError("a key point is not one of the candidates")
          }
          resolved = match.place
        }
        place = resolved
      }
      do {
        points.append(try KeyPoint(place: place, title: point.title, reason: point.reason))
      } catch {
        throw TranscriptAnswerError("\(error)")
      }
    }
    let normalized = try normalize(points, limit: count.upperBound)
    guard normalized.count >= count.lowerBound else {
      throw TranscriptAnswerError(
        "\(normalized.count) key points remained for \(count.lowerBound)…\(count.upperBound)")
    }
    if !normalized.isEmpty {
      do {
        _ = try KeyPoints(points: normalized, choice: .standard)
      } catch {
        throw TranscriptAnswerError("\(error)")
      }
    }
    return normalized
  }

  private static func normalize(_ raw: [KeyPoint], limit: Int) throws(TranscriptAnswerError) -> [KeyPoint] {
    guard !raw.isEmpty else { return [] }
    let trimmed = raw.count > limit ? Array(raw.prefix(limit)) : raw
    let sorted = trimmed.sorted { order($0.place) < order($1.place) }
    var result: [KeyPoint] = []
    for point in sorted {
      guard let previous = result.last else {
        result.append(point)
        continue
      }
      switch (previous.place, point.place) {
      case (.passage(let a), .passage(let b)):
        if b.number == a.number { continue }
        result.append(point)
      case (.time(let a), .time(let b)):
        let aEnd = a.end ?? a.start
        let bEnd = b.end ?? b.start
        if b.start >= aEnd {
          result.append(point)
        } else if b.start > a.start {
          do {
            let clampedPrev = try KeyPoint(
              place: .time(try TimeSpan(start: a.start, end: b.start)),
              title: previous.title, reason: previous.reason)
            result[result.count - 1] = clampedPrev
            result.append(point)
          } catch {
            continue
          }
        } else if bEnd <= aEnd {
          continue
        } else {
          do {
            let shifted = try KeyPoint(
              place: .time(try TimeSpan(start: aEnd, end: bEnd)),
              title: point.title, reason: point.reason)
            result.append(shifted)
          } catch {
            continue
          }
        }
      default:
        result.append(point)
      }
    }
    return result
  }

  private static func place(of point: Point, in units: KeyPointUnits, within range: Range<Int>)
    throws(TranscriptAnswerError) -> KeyPoint.Place
  {
    switch units {
    case .sentences(let segments):
      guard let start = point.start, let end = point.end else {
        throw TranscriptAnswerError("a key point has no start or end")
      }
      let from = segments[range.lowerBound].start - .seconds(1)
      let to = (segments[range.upperBound - 1].end) + .seconds(1)
      let startTime = try TranscriptAnswers.time(max(start, 0))
      let endTime = try TranscriptAnswers.time(end)
      let span: TimeSpan
      do {
        span = try TimeSpan(start: startTime, end: endTime)
      } catch {
        throw TranscriptAnswerError("a key point ends before it starts")
      }
      guard span.start >= from, (span.end ?? span.start) <= to else {
        throw TranscriptAnswerError("a key point at \(start)s–\(end)s is outside the transcript")
      }
      return .time(span)
    case .passages(let passages):
      guard let number = point.passage, number > 0, range.contains(number - 1) else {
        throw TranscriptAnswerError("a key point names a passage that is not there")
      }
      do {
        return .passage(try KeyPoint.Passage(number: number, text: passages[number - 1]))
      } catch {
        throw TranscriptAnswerError("\(error)")
      }
    }
  }

  private static func order(_ place: KeyPoint.Place) -> Duration {
    switch place {
    case .time(let span): span.start
    case .passage(let passage): .seconds(passage.number)
    }
  }

  private static func same(_ one: KeyPoint.Place, _ other: KeyPoint.Place) -> Bool {
    switch (one, other) {
    case (.time(let a), .time(let b)):
      near(a.start, b.start) && near(a.end ?? a.start, b.end ?? b.start)
    case (.passage(let a), .passage(let b)): a.number == b.number
    default: false
    }
  }

  private static func near(_ one: Duration, _ other: Duration) -> Bool {
    one - other <= .seconds(1) && other - one <= .seconds(1)
  }
}
