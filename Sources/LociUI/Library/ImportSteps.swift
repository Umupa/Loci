import LociModel
import SwiftUI

/// The import panel's steps on one line down their left: the video or audio, the site's subtitles,
/// recognition on this Mac, and translation. A step turned off folds away.
struct ImportSteps: View {
  @Environment(\.openPlace) private var openPlace
  @Binding var draft: ImportDraft
  /// `nil` for files on this Mac, which have no video step.
  let media: Media?
  let setup: MediaSetup?
  let offersSubtitles: Bool
  @State private var options: Feed<ModelOptions>?

  struct Media: Equatable {
    let isAudio: Bool
    let sizes: [ImportChoice.Quality: Int64]
  }

  private var showsSubtitles: Bool { offersSubtitles && media?.isAudio == false }

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      if let media { keeping(media) }
      if showsSubtitles { subtitles }
      recognition
      translation
    }
    .animation(Motion.standard, value: draft)
    .subscribing(AvailableModels(), into: $options)
  }

  private func keeping(_ media: Media) -> some View {
    ImportStep(
      symbol: Symbols.download, title: media.isAudio ? .loci("import.audio") : .loci("import.video"), on: true,
      connectedAbove: false, connectedBelow: true
    ) {
      EmptyView()
    } content: {
      VStack(spacing: Spacing.xs) {
        HStack(spacing: Spacing.xs) {
          ChoiceCard(chosen: draft.keeping == .local, action: { draft.keeping = .local }) {
            Label {
              Text(.loci("import.keepLocal"))
            } icon: {
              Image(systemName: Symbols.disk)
            }
          }
          ChoiceCard(chosen: draft.keeping == .online, action: { draft.keeping = .online }) {
            Label {
              Text(media.isAudio ? .loci("import.listenOnline") : .loci("import.watchOnline"))
            } icon: {
              Image(systemName: Symbols.online)
            }
          }
        }
        if draft.keeping == .local, !media.isAudio {
          HStack(spacing: Spacing.xs) {
            ForEach(ImportChoice.Quality.allCases, id: \.self) { quality in
              QualityCard(
                name: Self.name(of: quality), size: media.sizes[quality], chosen: draft.quality == quality
              ) {
                draft.quality = quality
              }
            }
          }
          .transition(.opacity.combined(with: .move(edge: .top)))
        }
      }
    }
  }

  private var subtitles: some View {
    ImportStep(
      symbol: Symbols.subtitles, title: .loci("import.siteSubtitles"), on: draft.subtitles,
      connectedAbove: media != nil, connectedBelow: true
    ) {
      if draft.offered.count > 1 {
        ImportPicker(
          selection: Binding(get: { draft.subtitleLanguage ?? "" }, set: { draft.subtitleLanguage = $0 }),
          options: draft.offered.map { ($0, Text(verbatim: Languages.name(of: $0))) })
      } else if let only = draft.offered.first {
        Text(verbatim: Languages.name(of: only)).font(.system(size: 12.5)).foregroundStyle(Palette.inkMuted)
      }
      StepSwitch(on: Binding(get: { draft.subtitles }, set: { draft.useSubtitles($0) }))
    } content: {
      EmptyView()
    }
  }

  private var recognition: some View {
    ImportStep(
      symbol: Symbols.recognizing, title: .loci("import.recognition"), on: draft.recognizes,
      connectedAbove: media != nil || showsSubtitles, connectedBelow: true
    ) {
      StepSwitch(on: Binding(get: { draft.recognizes }, set: { draft.recognize($0) }))
    } content: {
      SettingsWell {
        SettingRow(label: .loci("import.language")) {
          ImportPicker(
            selection: $draft.recognizing.language,
            options: [(String?.none, Text(.loci("import.detectLanguage")))]
              + Languages.spoken.map { (String?.some($0), Text(verbatim: Languages.name(of: $0))) })
        }
        SettingRow(label: .loci("import.model")) {
          ImportPicker(
            selection: $draft.recognizing.model,
            options: SpeechModel.allCases.map { ($0, modelTitle($0)) })
        }
      }
    }
  }

  private var translation: some View {
    ImportStep(
      symbol: Symbols.translate, title: .loci("import.translation"), on: draft.canTranslate && draft.translates,
      connectedAbove: true, connectedBelow: false
    ) {
      StepSwitch(on: $draft.translates)
        .disabled(!draft.canTranslate)
        .opacity(draft.canTranslate ? 1 : 0.45)
    } content: {
      SettingsWell {
        SettingRow(label: .loci("import.translateInto")) {
          ImportPicker(
            selection: $draft.translating.language,
            options: Languages.targets(keeping: draft.translating.language).map {
              ($0, Text(verbatim: Languages.name(of: $0)))
            })
        }
        SettingRow(label: .loci("import.model")) {
          if let options = options?.value, !options.groups.isEmpty {
            ModelChoiceMenu(
              groups: options.groups, selection: $draft.translating.model,
              shown: options.model(preferring: draft.translating.model, for: .translation),
              following: .loci("import.followSettings"))
          } else if options != nil {
            Button {
              openPlace(.settings(.models))
            } label: {
              Text(.loci("keypoints.configureModels"))
            }
            .buttonStyle(AmberButtonStyle())
          }
        }
      }
    }
  }

  /// The model's name, with its size when it is not on this Mac yet.
  private func modelTitle(_ model: SpeechModel) -> Text {
    let ready = setup?.speechModels.first { $0.model == model }?.state == .ready
    return ready ? model.title : Text(joining: model.title, Text(verbatim: "  " + model.sizeText))
  }

  static func name(of quality: ImportChoice.Quality) -> Text {
    switch quality {
    case .hd1080: Text(verbatim: "1080p")
    case .hd720: Text(verbatim: "720p")
    case .audio: Text(.loci("import.audioOnly"))
    }
  }
}
