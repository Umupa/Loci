import LociModel

/// Where things sit along a player's progress bar, as shares of its length from 0 to 1.
struct Timeline: Equatable {
  let length: Duration
  /// Where each chapter after the first begins; the bar is cut there.
  let cuts: [Double]
  /// The key points, drawn in amber.
  let keyPoints: [ClosedRange<Double>]
  let chapters: [Outline.Chapter]
  let points: [KeyPoint]

  init(length: Duration, outline: Outline?, keyPoints: [KeyPoint] = []) {
    self.length = length
    let chapters = outline?.chapters ?? []
    self.chapters = chapters
    self.points = keyPoints
    let share = { (time: Duration) in Self.share(time, of: length) }
    cuts = chapters.map(\.start).filter { $0 > .zero && $0 < length }.map(share)
    self.keyPoints = keyPoints.compactMap(\.span).compactMap { span in
      let start = share(span.start)
      let end = share(span.end ?? span.start)
      return start < 1 ? start...max(start, end) : nil
    }
  }

  /// The stretches of the bar between its cuts, one per chapter, the whole bar when there are none.
  var pieces: [ClosedRange<Double>] {
    let edges = [0] + cuts.filter { $0 > 0 && $0 < 1 } + [1]
    return zip(edges, edges.dropFirst()).filter { $0 < $1 }.map { $0...$1 }
  }

  /// What the bar says of the moment at `time`: the key point it falls in, or else its chapter.
  func mark(at time: Duration) -> Mark? {
    if let point = keyPoint(at: time) { return Mark(title: point.title, keyPoint: true) }
    return chapter(at: time).map { Mark(title: $0.title, keyPoint: false) }
  }

  struct Mark: Equatable {
    let title: String
    let keyPoint: Bool
  }

  func share(_ time: Duration) -> Double {
    Self.share(time, of: length)
  }

  /// The moment at a share of the bar.
  func time(at share: Double) -> Duration {
    .milliseconds(Int((min(max(share, 0), 1) * Double(length.roundedMilliseconds)).rounded()))
  }

  /// The chapter playing at `time`, if any has begun.
  func chapter(at time: Duration) -> Outline.Chapter? {
    chapters.last { $0.start <= time }
  }

  /// The key point whose time span covers `time`, if any.
  func keyPoint(at time: Duration) -> KeyPoint? {
    points.first { point in
      guard let span = point.span else { return false }
      let end = span.end ?? span.start
      return span.start <= time && time <= end
    }
  }

  static func share(_ time: Duration, of length: Duration) -> Double {
    let total = length.roundedMilliseconds
    guard total > 0 else { return 0 }
    return min(max(Double(time.roundedMilliseconds) / Double(total), 0), 1)
  }
}
