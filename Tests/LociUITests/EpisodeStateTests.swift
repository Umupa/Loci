import LociModel
import Testing

@testable import LociUI

/// E-S11–E-S15: what stands where an episode's transcript goes, and what its translate control offers.
struct EpisodeStateTests {
  static let item = EntityID()

  static func job(_ stage: Job.Stage, _ state: Job.State) -> Job {
    Job(item: item, stage: stage, state: state)
  }

  @Test func anEpisodeWithNothingMadeAndNoWorkOffersRecognition() {
    let state = EpisodeState(transcript: false, translated: false, translatable: false, job: nil)

    #expect(state.body == .offer)
    #expect(state.language == .none)
  }

  @Test func recognitionShowsHowFarItHasGotWhileSentencesGrow() {
    let running = EpisodeState(
      transcript: true, translated: false, translatable: true,
      job: Self.job(.transcribe, .running(progress: Fraction(0.42))))
    let waiting = EpisodeState(
      transcript: false, translated: false, translatable: false, job: Self.job(.transcribe, .queued))

    #expect(running.body == .growing(progress: Fraction(0.42)))
    #expect(waiting.body == .growing(progress: nil))
  }

  @Test func aTranscriptInTheReadersLanguageHasNoTranslateControl() {
    let state = EpisodeState(transcript: true, translated: false, translatable: false, job: nil)

    #expect(state.body == .transcript)
    #expect(state.language == .none)
  }

  @Test func aForeignTranscriptOffersTranslationThenShowsItsProgressThenTheChoice() {
    let offered = EpisodeState(transcript: true, translated: false, translatable: true, job: nil)
    let translating = EpisodeState(
      transcript: true, translated: false, translatable: true,
      job: Self.job(.translate, .running(progress: Fraction(0.5))))
    let translated = EpisodeState(transcript: true, translated: true, translatable: true, job: nil)

    #expect(offered.language == .offer)
    #expect(translating.language == .translating(Fraction(0.5)))
    #expect(translating.body == .transcript)
    #expect(translated.language == .translated)
  }

  @Test func aFailedTranslationIsToldOnTheButtonNotInPlaceOfTheTranscript() {
    let state = EpisodeState(
      transcript: true, translated: false, translatable: true,
      job: Self.job(.translate, .failed(Job.Failure(reason: "the model ran out of time"))))

    #expect(state.body == .transcript)
    #expect(state.language == .failed("the model ran out of time"))
  }

  @Test func workThatStoppedIsToldWhereTheTranscriptGoesWithItsFix() {
    let model = EpisodeState(
      transcript: false, translated: false, translatable: false,
      job: Self.job(.transcribe, .waiting(.speechModel(.recommended))))
    let paused = EpisodeState(
      transcript: true, translated: false, translatable: false,
      job: Self.job(.transcribe, .paused(progress: Fraction(0.3))))

    #expect(model.body == .stopped(.downloadModel(.recommended), nil, transcript: false))
    #expect(paused.body == .stopped(.resume, nil, transcript: true))
  }

  @Test func aPausedOrSteppedTranslationExposesItsStepCountAndPausedState() {
    let step = Job.WorkStep(done: 120, total: 600)
    let running = EpisodeState(
      transcript: true, translated: false, translatable: true,
      job: Job(item: Self.item, stage: .translate, state: .running(progress: Fraction(0.2)), step: step))
    let paused = EpisodeState(
      transcript: true, translated: false, translatable: true,
      job: Job(item: Self.item, stage: .translate, state: .paused(progress: Fraction(0.2)), step: step))

    #expect(running.language == .translating(Fraction(0.2), step: step))
    #expect(paused.language == .paused(Fraction(0.2), step: step))
    #expect(paused.body == .transcript)
  }
}
