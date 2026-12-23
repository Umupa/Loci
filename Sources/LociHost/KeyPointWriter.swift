import LociModel

/// Callbacks and initial checkpoint state for incremental, resumable key point picking.
public struct KeyPointProgress: Sendable {
  public let completedChunks: [Int: [KeyPoint]]
  public let onUpdate: @Sendable (KeyPointPicking) async -> Void
  public let onChunkDone: @Sendable (Int, [KeyPoint]) async -> Void

  public init(
    completedChunks: [Int: [KeyPoint]] = [:],
    onUpdate: @escaping @Sendable (KeyPointPicking) async -> Void = { _ in },
    onChunkDone: @escaping @Sendable (Int, [KeyPoint]) async -> Void = { _, _ in }
  ) {
    self.completedChunks = completedChunks
    self.onUpdate = onUpdate
    self.onChunkDone = onChunkDone
  }
}

extension TranscriptWriting {
  func keyPoints(of source: KeyPointSource, count: KeyPointCount, for reader: KeyPointReader)
    async throws(HostError) -> [KeyPoint]
  {
    try await keyPoints(of: source, count: count, for: reader, progress: nil)
  }

  func keyPoints(
    of source: KeyPointSource, count: KeyPointCount, for reader: KeyPointReader, progress: KeyPointProgress?
  ) async throws(HostError) -> [KeyPoint] {
    let (units, title, explicitPiece): (KeyPointUnits, String, Int?) =
      switch source {
      case .transcript(let transcript, let title):
        (.sentences(transcript.segments), title, outlinePiece == 200 ? nil : outlinePiece)
      case .article(let passages, let title):
        (.passages(passages), title, passagePiece == 150 ? nil : passagePiece)
      }
    guard units.count > 0 else { throw .invalidRequest("There is nothing to pick key points from.") }
    let wanted = min(count.range.lowerBound, units.count)...min(count.range.upperBound, units.count)
    let pieces = keyPointPieces(of: units, explicitSize: explicitPiece)
    guard pieces.count > 1 else {
      await progress?.onUpdate(.running(stage: .analyzing, progress: Fraction(0), done: 0, total: 1))
      let prompt = KeyPointPrompts.pick(
        units.lines(0..<units.count), of: units, title: title, count: wanted, for: reader)
      let call = Call(prompt, temperature: 0.15, priority: .foreground)
      let found = try await answerCall(call, piece: 1, of: 1) { reply throws(TranscriptAnswerError) in
        try KeyPointAnswers.points(in: reply, of: units, within: 0..<units.count, count: wanted)
      }
      await progress?.onUpdate(.running(stage: .analyzing, progress: Fraction(1), done: 1, total: 1))
      return found
    }

    var completed = progress?.completedChunks.filter { (0..<pieces.count).contains($0.key) } ?? [:]
    let totalPieces = pieces.count
    await progress?.onUpdate(
      .running(
        stage: .analyzing,
        progress: Fraction(Double(completed.count) / Double(totalPieces + 1)),
        done: completed.count, total: totalPieces))

    let pending: [(index: Int, range: Range<Int>)] = pieces.enumerated().compactMap { index, range in
      completed[index] == nil ? (index, range) : nil
    }
    let pick = {
      @Sendable (_: Int, entry: (index: Int, range: Range<Int>)) async throws(HostError)
        -> (Int, [KeyPoint]) in
      let suggest = 0...wanted.upperBound
      let prompt = KeyPointPrompts.pick(
        units.lines(entry.range), of: units, title: title, count: suggest, for: reader,
        piece: (entry.index + 1, totalPieces))
      let call = Call(prompt, temperature: 0.15, priority: .foreground)
      let found = try await answerCall(call, piece: entry.index + 1, of: totalPieces) {
        reply throws(TranscriptAnswerError) in
        try KeyPointAnswers.points(in: reply, of: units, within: entry.range, count: suggest)
      }
      return (entry.index, found)
    }

    try await Batches.runUnordered(pending, parallelism: parallelism, work: pick) {
      (_: Int, result: (Int, [KeyPoint])) async throws(HostError) in
      if Task.isCancelled { return }
      completed[result.0] = result.1
      await progress?.onChunkDone(result.0, result.1)
      let done = completed.count
      await progress?.onUpdate(
        .running(
          stage: .analyzing,
          progress: Fraction(Double(done) / Double(totalPieces + 1)),
          done: done, total: totalPieces))
    }

    if Task.isCancelled { throw .invalidRequest("The request was cancelled.") }
    let candidates = (0..<totalPieces).flatMap { completed[$0] ?? [] }
    guard !candidates.isEmpty else { throw .invalidRequest("The agent found nothing worth picking.") }
    await progress?.onUpdate(
      .running(
        stage: .merging,
        progress: Fraction(Double(totalPieces) / Double(totalPieces + 1)),
        done: totalPieces, total: totalPieces))
    let final = min(wanted.lowerBound, candidates.count)...min(wanted.upperBound, candidates.count)
    let prompt = KeyPointPrompts.choose(among: candidates, of: units, title: title, count: final, for: reader)
    let mergeCall = Call(prompt, temperature: 0.15, priority: .foreground)
    return try await answerCall(mergeCall, piece: 1, of: 1) { reply throws(TranscriptAnswerError) in
      try KeyPointAnswers.points(in: reply, of: units, within: 0..<units.count, count: final, among: candidates)
    }
  }

  private func keyPointPieces(of units: KeyPointUnits, explicitSize: Int?) -> [Range<Int>] {
    if let explicitSize {
      return stride(from: 0, to: units.count, by: explicitSize).map { $0..<min($0 + explicitSize, units.count) }
    }
    var ranges: [Range<Int>] = []
    var start = 0
    var chars = 0
    for index in 0..<units.count {
      let cost = units.charLength(at: index)
      if index > start, chars + cost > tokenBudgetChars {
        ranges.append(start..<index)
        start = index
        chars = 0
      }
      chars += cost
    }
    if start < units.count { ranges.append(start..<units.count) }
    return ranges
  }
}
