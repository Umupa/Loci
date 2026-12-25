enum Batches {
  static func pieces<Value>(of values: [Value], size: Int) -> [[Value]] {
    stride(from: 0, to: values.count, by: size).map { Array(values[$0..<min($0 + size, values.count)]) }
  }

  /// Pieces of `size` after a first one of `first`, which comes back sooner.
  static func pieces<Value>(of values: [Value], first: Int, size: Int) -> [[Value]] {
    guard values.count > first else { return values.isEmpty ? [] : [values] }
    return [Array(values.prefix(first))] + pieces(of: Array(values.dropFirst(first)), size: size)
  }

  /// Like `pieces(of:first:size:)`, closing a piece early once it holds `characters`, so none takes much longer than
  /// the others to come back.
  static func pieces(of texts: [String], first: Int, size: Int, characters: Int) -> [[String]] {
    pieces(of: texts, first: first, size: size).flatMap { piece in
      var split: [[String]] = []
      var held = 0
      for text in piece {
        if let last = split.indices.last, held + text.count <= characters {
          split[last].append(text)
          held += text.count
        } else {
          split.append([text])
          held = text.count
        }
      }
      return split
    }
  }

  static func run<Input: Sendable, Output: Sendable, Failure: Error>(
    _ inputs: [Input], parallelism: Int, isolation: isolated (any Actor)? = #isolation,
    work: @escaping @Sendable (Int, Input) async throws(Failure) -> Output,
    keep: (Output) async throws(Failure) -> Void
  ) async throws(Failure) {
    if parallelism <= 1 {
      for (index, input) in inputs.enumerated() {
        if Task.isCancelled { return }
        try await keep(work(index, input))
      }
      return
    }
    let failure: Failure? = await withTaskGroup(
      of: (Int, Result<Output, Failure>).self, isolation: isolation
    ) { group in
      var next = 0
      var finished: [Int: Result<Output, Failure>] = [:]
      for index in 0..<min(parallelism, inputs.count) {
        let input = inputs[index]
        group.addTask { (index, await result { () async throws(Failure) in try await work(index, input) }) }
      }
      while let (index, answer) = await group.next() {
        if Task.isCancelled {
          group.cancelAll()
          return nil
        }
        finished[index] = answer
        while let answer = finished.removeValue(forKey: next) {
          do throws(Failure) {
            try await keep(answer.get())
          } catch {
            group.cancelAll()
            return error
          }
          let following = next + parallelism
          if following < inputs.count {
            let input = inputs[following]
            group.addTask { (following, await result { () async throws(Failure) in try await work(following, input) }) }
          }
          next += 1
        }
      }
      return nil
    }
    if let failure { throw failure }
  }

  /// Runs up to `parallelism` pieces at once without head-of-line blocking: as soon as any piece finishes,
  /// `keep` receives its index and result and the next waiting piece is launched immediately.
  static func runUnordered<Input: Sendable, Output: Sendable, Failure: Error>(
    _ inputs: [Input], parallelism: Int, isolation: isolated (any Actor)? = #isolation,
    work: @escaping @Sendable (Int, Input) async throws(Failure) -> Output,
    keep: (Int, Output) async throws(Failure) -> Void
  ) async throws(Failure) {
    guard !inputs.isEmpty else { return }
    let width = max(1, parallelism)
    if width == 1 {
      for (index, input) in inputs.enumerated() {
        if Task.isCancelled { return }
        try await keep(index, work(index, input))
      }
      return
    }
    let failure: Failure? = await withTaskGroup(
      of: (Int, Result<Output, Failure>).self, isolation: isolation
    ) { group in
      var nextToStart = min(width, inputs.count)
      for index in 0..<nextToStart {
        let input = inputs[index]
        group.addTask { (index, await result { () async throws(Failure) in try await work(index, input) }) }
      }
      while let (index, answer) = await group.next() {
        if Task.isCancelled {
          group.cancelAll()
          return nil
        }
        let value: Output
        do throws(Failure) {
          value = try answer.get()
        } catch {
          group.cancelAll()
          return error
        }
        if nextToStart < inputs.count {
          let launch = nextToStart
          nextToStart += 1
          let input = inputs[launch]
          group.addTask { (launch, await result { () async throws(Failure) in try await work(launch, input) }) }
        }
        do throws(Failure) {
          try await keep(index, value)
        } catch {
          group.cancelAll()
          return error
        }
      }
      return nil
    }
    if let failure { throw failure }
  }

  private static func result<Value: Sendable, Failure: Error>(
    _ body: () async throws(Failure) -> Value
  ) async -> Result<Value, Failure> {
    do {
      return .success(try await body())
    } catch {
      return .failure(error)
    }
  }
}
