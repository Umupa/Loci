import LociModel
import SwiftUI

/// Where translating an article stands, as the reader shows it.
struct ArticleLanguage: Equatable {
  let translation: ArticleTranslation?
  let progress: TranslationProgress?

  var running: Bool { progress?.isRunning == true }
  var paused: Bool { progress?.isPaused == true }
  var active: Bool { running || paused }

  /// The translation to set the text with in `mode`, once any of it has arrived.
  func shown(_ mode: SubtitleMode, order: SubtitleStyle.BilingualOrder) -> ShownTranslation? {
    guard mode != .original else { return nil }
    return translation.map { ShownTranslation(passages: $0.bySource, mode: mode, order: order) }
  }
}

/// The translate button in the top corner of an article in another language. Before there is a translation it
/// asks for one, or opens the model services when none is configured to translate; while running or paused it
/// opens a live progress popover with pause/resume/cancel and language switching; once complete it chooses
/// between the original, bilingual, and translation modes.
struct TranslateButton: View {
  let language: ArticleLanguage
  @Binding var mode: SubtitleMode
  @Binding var order: SubtitleStyle.BilingualOrder
  let translate: () -> Void
  var pause: () -> Void = {}
  var resume: () -> Void = {}
  var cancel: () -> Void = {}
  @Environment(\.openPlace) private var openPlace
  @State private var hovering = false
  @State private var showingProgress = false
  @State private var options: Feed<ModelOptions>?

  var body: some View {
    Group {
      if language.active {
        Button {
          showingProgress.toggle()
        } label: {
          face
        }
        .buttonStyle(PressStyle())
        .popover(isPresented: $showingProgress, arrowEdge: .bottom) {
          if let share = language.progress?.fraction {
            ArticleJobPopover(
              title: .loci("article.translating"), unit: .loci("article.translateUnit"), share: share,
              counts: language.progress?.counts, paused: language.paused, pause: pause, resume: resume,
              cancel: cancel, close: { showingProgress = false }
            ) {
              if language.translation != nil {
                Rectangle().fill(Palette.line).frame(height: Size.hairline)
                languageChoices
              }
            }
          }
        }
      } else if language.translation == nil {
        Button {
          guard configured else {
            openPlace(.settings(.models))
            return
          }
          mode = .both
          translate()
        } label: {
          face
        }
        .buttonStyle(PressStyle())
      } else {
        Menu {
          Picker(selection: shown) {
            Text(SubtitleMode.original.name).tag(Bilingual?.none)
            ForEach(Bilingual.allCases, id: \.self) { Text($0.name).tag(Bilingual?.some($0)) }
          } label: {
            EmptyView()
          }
          .pickerStyle(.inline)
          if case .failed = language.progress {
            Divider()
            Button(action: translate) { Text(.loci("article.translateAgain")) }
          }
        } label: {
          face
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .frame(width: Size.iconButton, height: Size.iconButton)
      }
    }
    .onHover { hovering = $0 }
    .help(Text(help))
    .accessibilityLabel(Text(help))
    .subscribing(AvailableModels(), into: $options)
    .onChange(of: language.active) { _, active in
      if !active { showingProgress = false }
    }
  }

  private var languageChoices: some View {
    VStack(alignment: .leading, spacing: 2) {
      choiceRow(title: SubtitleMode.original.name, selected: shown.wrappedValue == nil) {
        shown.wrappedValue = nil
      }
      ForEach(Bilingual.allCases, id: \.self) { choice in
        choiceRow(title: choice.name, selected: shown.wrappedValue == choice) {
          shown.wrappedValue = choice
        }
      }
    }
  }

  private func choiceRow(title: LocalizedStringResource, selected: Bool, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      HStack(spacing: Spacing.xs) {
        Image(systemName: Symbols.done)
          .font(.system(size: 11, weight: .semibold))
          .foregroundStyle(Palette.accent)
          .opacity(selected ? 1 : 0)
          .frame(width: 14)
        Text(title)
          .font(.system(size: 12.5))
          .foregroundStyle(selected ? Palette.ink : Palette.inkMuted)
        Spacer(minLength: 0)
      }
      .padding(.horizontal, Spacing.xs)
      .padding(.vertical, 5)
      .background(RoundedRectangle(cornerRadius: Radius.row).fill(selected ? Palette.fill : .clear))
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
  }

  /// The original alone, or which of the two languages leads.
  private var shown: Binding<Bilingual?> {
    Binding {
      mode == .original ? nil : Bilingual(mode: mode, order: order)
    } set: { choice in
      if let choice { choice.apply(to: &mode, &order) } else { mode = .original }
    }
  }

  /// Whether a model is there to translate with; taken as so until the options have come.
  private var configured: Bool {
    guard let options = options?.value else { return true }
    return options.model(preferring: nil, for: .translation) != nil
  }

  private var face: some View {
    ZStack {
      if let share = language.progress?.fraction {
        Circle().stroke(Palette.line, lineWidth: 1.5)
        Circle()
          .trim(from: 0, to: max(share.value, 0.04))
          .stroke(
            language.paused ? Palette.accent.opacity(0.45) : Palette.accent,
            style: StrokeStyle(lineWidth: 1.5, lineCap: .round)
          )
          .rotationEffect(.degrees(-90))
      }
      glyph
        .foregroundStyle(tint)
    }
    .padding(2)
    .frame(width: Size.iconButton, height: Size.iconButton)
    .background(RoundedRectangle(cornerRadius: Radius.row).fill(hovering ? Palette.fillStrong : .clear))
    .contentShape(Rectangle())
  }

  @ViewBuilder private var glyph: some View {
    if language.paused {
      Image(systemName: Symbols.pause).font(.system(size: 9, weight: .bold))
    } else if language.running {
      Image(systemName: Symbols.translate).font(.system(size: 10, weight: .medium))
    } else if failed {
      Image(systemName: Symbols.retry).font(.system(size: 13, weight: .semibold))
    } else {
      Image(systemName: Symbols.translate).font(.system(size: 13, weight: .medium))
    }
  }

  private var tint: Color {
    if failed { return Palette.failure }
    if language.paused { return Palette.accentInk }
    return hovering || shownTranslated ? Palette.ink : Palette.inkMuted
  }

  private var failed: Bool {
    if case .failed = language.progress { true } else { false }
  }

  private var shownTranslated: Bool { language.translation != nil && mode != .original }

  private var help: LocalizedStringResource {
    switch language.progress {
    case .running: .loci("article.translating")
    case .paused: .loci("article.translationPaused")
    case .failed(let reason): .loci("article.translationFailed \(reason)")
    case nil:
      if language.translation != nil {
        .loci("article.languages")
      } else if configured {
        .loci("article.translate")
      } else {
        .loci("keypoints.configureModels")
      }
    }
  }
}
