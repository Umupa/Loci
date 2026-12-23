import LociModel

/// What a host is busy with that restarting Loci would cut short, for the updater to wait on.
public enum HostBusy {
  /// The library stages that a restart would set back.
  static let heavyStages: Set<Job.Stage> = [.download, .transcribe, .diarize]

  /// What `host` is busy with now, then again whenever that changes; `nil` while it is idle. It follows the
  /// host across a reset of the data folder, when the deferred host hands over to a new one.
  public static func of(_ host: any LociModel.Host) -> AsyncStream<Busy?> {
    of(jobs: {
      AsyncStream { continuation in
        let forwarding = Task {
          for await case .value(let jobs) in host.subscribe(AllJobs()) { continuation.yield(jobs) }
          continuation.finish()
        }
        continuation.onTermination = { _ in forwarding.cancel() }
      }
    })
  }

  /// Watches the library's jobs. A subscription that ends after it delivered is made again, with its last value
  /// forgotten, since the host it came from has gone; one that ends without delivering anything is not, so a
  /// host that cannot be reached is not asked over and over.
  static func of(jobs: @escaping @Sendable () -> AsyncStream<[Job]>) -> AsyncStream<Busy?> {
    let (stream, continuation) = AsyncStream.makeStream(of: Busy?.self, bufferingPolicy: .bufferingNewest(1))
    let watching = Task {
      var last: Busy??
      while !Task.isCancelled {
        var delivered = false
        for await running in jobs() {
          delivered = true
          let now = busy(jobs: running)
          if last != .some(now) { continuation.yield(now) }
          last = now
        }
        guard delivered else { break }
        if last != .some(nil) { continuation.yield(nil) }
        last = .some(nil)
      }
      continuation.finish()
    }
    continuation.onTermination = { _ in watching.cancel() }
    return stream
  }

  /// Returns `.library` while a heavy job stage is running.
  static func busy(jobs: [Job]) -> Busy? {
    let heavy = jobs.contains { job in
      guard case .running = job.state else { return false }
      return heavyStages.contains(job.stage)
    }
    return heavy ? .library : nil
  }
}
