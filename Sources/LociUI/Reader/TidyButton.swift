import LociModel
import SwiftUI

/// Where tidying an article stands, as its reader shows it; text that is not an article has none.
struct ArticleTidiness: Equatable {
  let progress: TidyProgress?

  var running: Bool { progress?.isRunning == true }
  var active: Bool { progress?.isRunning == true || progress?.isPaused == true }
}

/// What the tidy button shows: what it does when clicked, while it runs or pauses, once it is done and when it failed.
enum TidyFace: Equatable {
  case ready
  case running(Fraction)
  case paused(Fraction)
  case tidied
  case failed(String)
  /// Another piece of work on the article is going; tidying waits for it.
  case waiting

  init(progress: TidyProgress?, translating: Bool, justTidied: Bool) {
    switch progress {
    case .running(let share, _, _): self = .running(share)
    case .paused(let share, _, _): self = .paused(share)
    case .failed(let reason): self = .failed(reason)
    case nil: self = translating ? .waiting : justTidied ? .tidied : .ready
    }
  }

  var clickable: Bool {
    switch self {
    case .ready, .running, .paused, .failed: true
    case .tidied, .waiting: false
    }
  }

  var activeShare: Fraction? {
    switch self {
    case .running(let share), .paused(let share): share
    default: nil
    }
  }

  var isPaused: Bool {
    if case .paused = self { true } else { false }
  }
}

/// The tidy button beside the translate button over an article. Clicking it has a model tidy the article in
/// place; a ring fills while it does (and clicking opens live progress with pause/resume/cancel), a check shows
/// for a moment when the tidied text is in, and an exclamation mark says it failed, with the reason on hover and
/// another try on click. Without a tool model configured, it opens the model services.
struct TidyButton: View {
  let progress: TidyProgress?
  let translating: Bool
  let tidy: () -> Void
  var pause: () -> Void = {}
  var resume: () -> Void = {}
  var cancel: () -> Void = {}
  @Environment(\.openPlace) private var openPlace
  @Environment(\.reducesMotion) private var reduceMotion
  @State private var hovering = false
  @State private var justTidied = false
  @State private var showingProgress = false
  @State private var options: Feed<ModelOptions>?

  private var face: TidyFace { TidyFace(progress: progress, translating: translating, justTidied: justTidied) }

  var body: some View {
    Button {
      switch face {
      case .running, .paused:
        showingProgress.toggle()
      case .ready, .failed:
        guard configured else {
          openPlace(.settings(.models))
          return
        }
        tidy()
      case .tidied, .waiting:
        break
      }
    } label: {
      label
    }
    .buttonStyle(PressStyle())
    .disabled(!face.clickable)
    .onHover { hovering = $0 }
    .help(Text(help))
    .accessibilityLabel(Text(help))
    .popover(isPresented: $showingProgress, arrowEdge: .bottom) {
      if let share = face.activeShare {
        ArticleJobPopover(
          title: .loci("article.tidying"), unit: .loci("article.tidyUnit"), share: share, counts: progress?.counts,
          paused: face.isPaused, pause: pause, resume: resume, cancel: cancel
        ) {
          showingProgress = false
        }
      }
    }
    .subscribing(AvailableModels(), into: $options)
    .onChange(of: progress) { before, now in
      if now == nil || !((now?.isRunning == true) || (now?.isPaused == true)) { showingProgress = false }
      guard case .running = before, now == nil else { return }
      withAnimation(reduceMotion ? nil : Motion.quick) { justTidied = true }
    }
    .task(id: justTidied) {
      guard justTidied else { return }
      try? await Task.sleep(for: .seconds(2.5))
      withAnimation(reduceMotion ? nil : Motion.quick) { justTidied = false }
    }
  }

  private var configured: Bool {
    guard let options = options?.value else { return true }
    return options.model(preferring: nil, for: .tool) != nil
  }

  private var label: some View {
    ZStack {
      if let share = face.activeShare {
        Circle().stroke(Palette.line, lineWidth: 1.5)
        Circle()
          .trim(from: 0, to: max(share.value, 0.04))
          .stroke(
            face.isPaused ? Palette.accent.opacity(0.45) : Palette.accent,
            style: StrokeStyle(lineWidth: 1.5, lineCap: .round)
          )
          .rotationEffect(.degrees(-90))
      }
      glyph
        .foregroundStyle(tint)
        .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
    }
    .padding(2)
    .frame(width: Size.iconButton, height: Size.iconButton)
    .background(
      RoundedRectangle(cornerRadius: Radius.row).fill(hovering && face.clickable ? Palette.fillStrong : .clear)
    )
    .contentShape(Rectangle())
  }

  @ViewBuilder private var glyph: some View {
    switch face {
    case .tidied:
      Image(systemName: Symbols.done).font(.system(size: 13, weight: .medium))
    case .failed:
      Image(systemName: Symbols.retry).font(.system(size: 13, weight: .semibold))
    case .running:
      TidyFrame()
        .stroke(style: StrokeStyle(lineWidth: 1.25, lineCap: .round, lineJoin: .round))
        .frame(width: 10, height: 10)
    case .paused:
      Image(systemName: Symbols.pause).font(.system(size: 9, weight: .bold))
    case .ready, .waiting:
      TidyFrame()
        .stroke(style: StrokeStyle(lineWidth: 1.4, lineCap: .round, lineJoin: .round))
        .frame(width: 15, height: 15)
    }
  }

  private var tint: Color {
    switch face {
    case .tidied: Palette.accent
    case .failed: Palette.failure
    case .waiting: Palette.inkFaint
    case .paused: Palette.accentInk
    case .ready, .running: hovering ? Palette.ink : Palette.inkMuted
    }
  }

  private var help: LocalizedStringResource {
    switch face {
    case .ready: configured ? .loci("article.tidy") : .loci("keypoints.configureModels")
    case .running: .loci("article.tidying")
    case .paused: .loci("article.tidyPaused")
    case .tidied: .loci("article.tidied")
    case .failed(let reason): .loci("article.tidyFailed \(reason)")
    case .waiting: .loci("article.tidyWaits")
    }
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
