import LociModel
import SwiftUI

/// What the conversation in the side column sits beside, which sets the preset questions over its field.
enum ReadingScene: Hashable, CaseIterable {
  case article, paper, video, podcast, lesson, course

  /// Books are read without the side column, and a repository is only a course's source.
  init?(_ kind: Item.Kind) {
    switch kind {
    case .article: self = .article
    case .paper: self = .paper
    case .video: self = .video
    case .audio: self = .podcast
    case .book, .repository: return nil
    }
  }
}

/// A question asked in one click from over the field of the conversation beside something read.
enum PresetQuestion: Hashable {
  case sumUp, argument, doubts, connect
  case problem, method, evidence, limits
  case videoAbout, moments, speaker
  case episodeAbout, guests, disagree, keeper
  case anotherWay, example, tradeoffs, pitfalls
  case whereToStart, lessonsFit, writeNext
  case explain, why

  var words: LocalizedStringResource {
    switch self {
    case .sumUp: .loci("preset.sumUp")
    case .argument: .loci("preset.argument")
    case .doubts: .loci("preset.doubts")
    case .connect: .loci("preset.connect")
    case .problem: .loci("preset.problem")
    case .method: .loci("preset.method")
    case .evidence: .loci("preset.evidence")
    case .limits: .loci("preset.limits")
    case .videoAbout: .loci("preset.videoAbout")
    case .moments: .loci("preset.moments")
    case .speaker: .loci("preset.speaker")
    case .episodeAbout: .loci("preset.episodeAbout")
    case .guests: .loci("preset.guests")
    case .disagree: .loci("preset.disagree")
    case .keeper: .loci("preset.keeper")
    case .anotherWay: .loci("preset.anotherWay")
    case .example: .loci("preset.example")
    case .tradeoffs: .loci("preset.tradeoffs")
    case .pitfalls: .loci("preset.pitfalls")
    case .whereToStart: .loci("preset.whereToStart")
    case .lessonsFit: .loci("preset.lessonsFit")
    case .writeNext: .loci("preset.writeNext")
    case .explain: .loci("preset.explain")
    case .why: .loci("preset.why")
    }
  }

  /// What is sent, in the language the view is shown in.
  func text(in locale: Locale) -> String {
    var words = words
    words.locale = locale
    return String(localized: words)
  }

  /// The questions offered over the field: about the passage being asked about when there is one, otherwise about
  /// what is open; none while something is typed or Loci is answering.
  static func offered(in scene: ReadingScene?, passage: Bool, typed: String, busy: Bool) -> [PresetQuestion] {
    guard let scene, !busy, typed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return [] }
    if passage { return [.explain, .example, .anotherWay, .why] }
    return switch scene {
    case .article: [.sumUp, .argument, .doubts, .connect]
    case .paper: [.problem, .method, .evidence, .limits]
    case .video: [.videoAbout, .moments, .speaker, .doubts]
    case .podcast: [.episodeAbout, .guests, .disagree, .keeper]
    case .lesson: [.sumUp, .anotherWay, .example, .tradeoffs, .pitfalls]
    case .course: [.whereToStart, .lessonsFit, .writeNext]
    }
  }
}

/// The preset questions as a row of small capsules, wrapping onto a second line in a narrow column.
struct PresetQuestionRow: View {
  let questions: [PresetQuestion]
  let send: (PresetQuestion) -> Void

  var body: some View {
    FlowRow(spacing: 6) {
      ForEach(questions, id: \.self) { reply in
        PresetQuestionChip(reply: reply) { send(reply) }
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }
}

private struct PresetQuestionChip: View {
  let reply: PresetQuestion
  let action: () -> Void
  @State private var hovering = false

  var body: some View {
    Button(action: action) {
      Text(reply.words)
        .font(.system(size: 12.5))
        .foregroundStyle(hovering ? Palette.ink : Palette.inkMuted)
        .lineLimit(1)
        .padding(.horizontal, 11)
        .padding(.vertical, 6)
        .background {
          Capsule(style: .circular).fill(.ultraThinMaterial)
          Capsule(style: .circular).fill(hovering ? Palette.fillStrong : Palette.composerGlass)
        }
        .overlay(Capsule(style: .circular).strokeBorder(Palette.composerEdge, lineWidth: Size.hairline))
        .contentShape(Capsule(style: .circular))
    }
    .buttonStyle(AnswerPress(scale: 0.96))
    .onHover { hovering = $0 }
    .animation(Motion.quick, value: hovering)
  }
}
