import LociModel
import SwiftUI

/// What the reader can have done to an article.
struct ArticleActions {
  let translate: () -> Void
  let tidy: () -> Void
  var pause: () -> Void = {}
  var resume: () -> Void = {}
  var cancel: () -> Void = {}
}

/// The one button over an article for what a model does to it. An article in another language is translated and
/// tidied by one click; one in the reader's language is tidied. A ring fills while it works, and a click then opens
/// how far it has got. When it failed a click says why, with what to do about it.
struct ArticleButton: View {
  let work: ArticleWork
  @Binding var mode: SubtitleMode
  @Binding var order: SubtitleStyle.BilingualOrder
  let actions: ArticleActions
  @Environment(\.openPlace) private var openPlace
  @State private var open = false
  @State private var options: Feed<ModelOptions>?

  var body: some View {
    let face = work.face
    Group {
      if case .translated = face {
        languageMenu
      } else {
        Button {
          click(face)
        } label: {
          ArticleFace(face: face, translated: false)
        }
        .buttonStyle(PressStyle())
        .popover(isPresented: $open, arrowEdge: .bottom) { card(face) }
      }
    }
    .help(Text(help(face)))
    .accessibilityLabel(Text(help(face)))
    .subscribing(AvailableModels(), into: $options)
    .onChange(of: isQuiet(face)) { _, quiet in if quiet { open = false } }
  }

  private func isQuiet(_ face: ArticleWork.Face) -> Bool {
    switch face {
    case .ready, .translated: true
    case .working, .failed: false
    }
  }

  private func click(_ face: ArticleWork.Face) {
    switch face {
    case .ready(let kind): start(kind)
    case .working, .failed: open.toggle()
    case .translated: break
    }
  }

  private func start(_ kind: ArticleWork.Kind) {
    guard configured(for: kind) else {
      openPlace(.settings(.models))
      return
    }
    switch kind {
    case .translating:
      if mode == .original { mode = .both }
      actions.translate()
    case .tidying: actions.tidy()
    }
  }

  @ViewBuilder private func card(_ face: ArticleWork.Face) -> some View {
    switch face {
    case .working(let kind, let share, let paused):
      ArticleJobPopover(
        title: kind == .translating ? .loci("article.translating") : .loci("article.tidying"),
        unit: .loci("article.translateUnit"), share: share, counts: work.counts, paused: paused,
        pause: actions.pause, resume: actions.resume, cancel: actions.cancel, close: { open = false })
    case .failed(let kind, let reason):
      ArticleFailureCard(
        kind: kind, reason: reason,
        retry: {
          open = false
          start(kind)
        },
        settings: {
          open = false
          openPlace(.settings(.models))
        })
    case .ready, .translated:
      EmptyView()
    }
  }

  private var languageMenu: some View {
    Menu {
      Picker(selection: shown) {
        Text(SubtitleMode.original.name).tag(Bilingual?.none)
        ForEach(Bilingual.allCases, id: \.self) { Text($0.name).tag(Bilingual?.some($0)) }
      } label: {
        EmptyView()
      }
      .pickerStyle(.inline)
      if work.tidiness != nil {
        Divider()
        Button {
          start(.tidying)
        } label: {
          Text(.loci("article.tidy"))
        }.changesData()
      }
    } label: {
      ArticleFace(face: .translated, translated: mode != .original)
    }
    .menuStyle(.button)
    .buttonStyle(.plain)
    .menuIndicator(.hidden)
    .fixedSize()
  }

  /// The original alone, or which of the two languages leads.
  private var shown: Binding<Bilingual?> {
    Binding {
      mode == .original ? nil : Bilingual(mode: mode, order: order)
    } set: { choice in
      if let choice { choice.apply(to: &mode, &order) } else { mode = .original }
    }
  }

  /// Whether a model is there to do it; taken as so until the options have come.
  private func configured(for kind: ArticleWork.Kind) -> Bool {
    guard let options = options?.value else { return true }
    return options.model(preferring: nil, for: kind == .translating ? .translation : .tool) != nil
  }

  private func help(_ face: ArticleWork.Face) -> LocalizedStringResource {
    switch face {
    case .ready(let kind):
      guard configured(for: kind) else { return .loci("keypoints.configureModels") }
      return kind == .translating ? .loci("article.translateAndTidy") : .loci("article.tidy")
    case .working(let kind, _, let paused):
      if paused { return .loci("article.jobPaused") }
      return kind == .translating ? .loci("article.translating") : .loci("article.tidying")
    case .failed(let kind, _): return Self.failed(kind)
    case .translated: return .loci("article.languages")
    }
  }

  static func failed(_ kind: ArticleWork.Kind) -> LocalizedStringResource {
    kind == .translating ? .loci("job.failedTranslate") : .loci("job.failedTidy")
  }
}

/// The glyph of the article button, in a ring while work goes on.
private struct ArticleFace: View {
  let face: ArticleWork.Face
  /// The translation shows.
  let translated: Bool

  var body: some View {
    BarFace(on: translated) {
      ZStack {
        if case .working(_, let share, let paused) = face {
          Circle().stroke(Palette.lineStrong, lineWidth: 1.5)
          Circle()
            .trim(from: 0, to: max(share.value, 0.04))
            .stroke(
              paused ? Palette.Active.fill.opacity(0.45) : Palette.Active.fill,
              style: StrokeStyle(lineWidth: 1.5, lineCap: .round)
            )
            .rotationEffect(.degrees(-90))
        }
        glyph
      }
      .padding(3)
    }
  }

  @ViewBuilder private var glyph: some View {
    switch face {
    case .working(_, _, paused: true): Image(systemName: Symbols.pause).font(.system(size: 9, weight: .bold))
    case .working(.translating, _, _): Image(systemName: Symbols.translate).font(.system(size: 9, weight: .medium))
    case .working(.tidying, _, _): tidy(10)
    case .failed:
      Image(systemName: Symbols.attention).font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.failure)
    case .ready(.tidying): tidy(15)
    case .ready(.translating), .translated: Image(systemName: Symbols.translate)
    }
  }

  private func tidy(_ side: CGFloat) -> some View {
    TidyFrame()
      .stroke(style: StrokeStyle(lineWidth: 1.35, lineCap: .round, lineJoin: .round))
      .frame(width: side, height: side)
  }
}

/// Why translating or tidying failed, in the service's own words, and what to do about it.
struct ArticleFailureCard: View {
  let kind: ArticleWork.Kind
  let reason: String
  let retry: () -> Void
  let settings: () -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.s) {
      Text(ArticleButton.failed(kind)).font(Typography.buttonStrong).foregroundStyle(Palette.ink)
      Text(verbatim: reason)
        .font(Typography.caption)
        .foregroundStyle(Palette.inkMuted)
        .textSelection(.enabled)
        .fixedSize(horizontal: false, vertical: true)
      HStack(spacing: Spacing.xs) {
        Button(action: retry) { Text(.loci("job.retry")) }.buttonStyle(AmberButtonStyle()).changesData()
        Button(action: settings) { Text(.loci("settings.models")) }.buttonStyle(QuietButtonStyle())
      }
    }
    .padding(Spacing.m)
    .frame(width: 280, alignment: .leading)
  }
}

/// Corner marks framing tidy lines of text, for formatting an article.
private struct TidyFrame: Shape {
  func path(in rect: CGRect) -> Path {
    let x = { (share: CGFloat) in rect.minX + rect.width * share / 15 }
    let y = { (share: CGFloat) in rect.minY + rect.height * share / 15 }
    var path = Path()
    path.move(to: CGPoint(x: x(2.0), y: y(4.5)))
    path.addLine(to: CGPoint(x: x(2.0), y: y(2.0)))
    path.addLine(to: CGPoint(x: x(4.5), y: y(2.0)))
    path.move(to: CGPoint(x: x(13.0), y: y(10.5)))
    path.addLine(to: CGPoint(x: x(13.0), y: y(13.0)))
    path.addLine(to: CGPoint(x: x(10.5), y: y(13.0)))
    path.move(to: CGPoint(x: x(4.2), y: y(5.0)))
    path.addLine(to: CGPoint(x: x(10.8), y: y(5.0)))
    path.move(to: CGPoint(x: x(4.2), y: y(7.6)))
    path.addLine(to: CGPoint(x: x(10.8), y: y(7.6)))
    path.move(to: CGPoint(x: x(4.2), y: y(10.2)))
    path.addLine(to: CGPoint(x: x(8.6), y: y(10.2)))
    return path
  }
}
