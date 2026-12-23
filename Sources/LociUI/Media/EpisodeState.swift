import LociModel

/// What an episode's page shows where its transcript goes, and what its translate control offers, as the
/// transcript, its translations and the work on it say.
struct EpisodeState: Equatable {
  let body: Body
  let language: Language

  enum Body: Equatable {
    /// Nothing is made and nothing is under way: recognition is offered.
    case offer
    /// Sentences are being made, from recognition or the stages before it; `progress` while it can be told.
    case growing(progress: Fraction?)
    /// The transcript as it is.
    case transcript
    /// Work stopped and waits for the reader, with or without a transcript yet.
    case stopped(JobLine.Fix, JobLine.Problem?, transcript: Bool)
  }

  enum Language: Equatable {
    /// The transcript is in the reader's language, or there is none.
    case none
    /// Another language, not translated yet.
    case offer
    case translating(Fraction?, step: Job.WorkStep? = nil)
    case paused(Fraction?, step: Job.WorkStep? = nil)
    case failed(String)
    /// The original, both, or the translation can be chosen.
    case translated
  }

  init(transcript: Bool, translated: Bool, translatable: Bool, job: Job?) {
    let line = JobLine(job)
    let atTranslation = job?.stage == .translate
    switch line {
    case .action(let fix, let problem) where !(atTranslation && transcript):
      body = .stopped(fix, problem, transcript: transcript)
    case .working(_, let progress) where job?.stage == .transcribe:
      body = .growing(progress: progress)
    case .working where !transcript:
      body = .growing(progress: nil)
    default:
      body = transcript ? .transcript : .offer
    }
    language = Self.language(
      transcript: transcript, translated: translated, translatable: translatable,
      job: atTranslation ? job : nil)
  }

  private static func language(transcript: Bool, translated: Bool, translatable: Bool, job: Job?) -> Language {
    if translated { return .translated }
    guard transcript, translatable else { return .none }
    switch job?.state {
    case .queued: return .translating(nil, step: job?.step)
    case .running(let progress, _): return .translating(progress, step: job?.step)
    case .paused(let progress): return .paused(progress, step: job?.step)
    case .failed(let failure): return .failed(failure.reason)
    case .waiting(.modelService): return .failed("No model service is configured to translate.")
    case .waiting, .done, nil: return .offer
    }
  }
}
