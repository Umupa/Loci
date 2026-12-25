import LociModel
import LociReaderKit
import SwiftUI

/// A video or audio item: the player, or an episode's page, on the left, and beside it the transcript of a
/// video, the key points, the conversation with Loci reading along, and the highlights; or how subtitles look,
/// while that is open. Space plays and pauses, ← → jump five seconds, < > change speed, C toggles subtitles,
/// F toggles immersive full screen, K toggles key points only.
struct MediaScreen: View {
  @Environment(\.host) private var host
  @Environment(\.standIns) private var standIns
  @Environment(\.changesAllowed) private var changesAllowed
  @Environment(\.openPlace) private var openPlace
  @Environment(\.browser) private var browser
  @Environment(\.showFailure) private var showFailure
  @Environment(\.machineChoice) private var machineChoice
  @Environment(\.deletions) private var deletions
  @Environment(\.undoManager) private var undoManager
  @Environment(\.nowPlaying) private var nowPlaying
  let item: Item
  let initialTime: Duration?
  /// The page's own player, which the window takes over once an episode plays.
  @State private var own: Player
  @State private var media: Feed<MediaPage>?
  @State private var job: Feed<Job?>?
  @State private var notes: Feed<[Note]>?
  @State private var keyPoints: Feed<KeyPointsPage>?
  @State private var tab: MediaTab
  @State private var visitedTabs: Set<MediaTab> = []
  @AppStorage(SubtitleMode.key) private var subtitles = SubtitleMode.both
  @AppStorage(SubtitleStyle.key) private var style = SubtitleStyle.standard
  @State private var styling = false
  @State private var onlyKeyPoints = false
  @State private var frames = KeyPointFrames()
  @AppStorage("subtitlesShown") private var subtitlesShown = true
  @State private var menuOpen = false
  @State private var follow = TranscriptFollow()
  @State private var chosen: ClosedRange<Int>?
  @State private var searching = false
  @State private var fullScreen = false
  @AppStorage(SidePanelMemory.key) private var panelShown = SidePanelMemory.shownAtFirst
  /// Opened over the stage in a window too narrow to have it beside.
  @State private var panelOver = false
  @State private var panelMounted = false
  @State private var width: CGFloat = 0
  @State private var opened = false
  @FocusState private var focused: Bool

  init(item: Item, initialTime: Duration? = nil) {
    self.item = item
    self.initialTime = initialTime
    _own = State(initialValue: Player(start: .zero, length: item.length))
    _tab = State(initialValue: MediaTab.all(for: item)[0].value)
  }

  /// The window's player while this item plays there, the page's own otherwise.
  private var player: Player {
    nowPlaying?.player(of: item.id) ?? own
  }

  private var isEpisode: Bool { if case .audio = item.kind { true } else { false } }

  var body: some View {
    let panelOpen = !fullScreen && (layout.besideStage || layout.overStage)
    ZStack(alignment: .trailing) {
      stage
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .onTapGesture {
          menuOpen = false
          chosen = nil
        }
        .padding(.trailing, !fullScreen && layout.besideStage ? Size.mediaPanel : 0)
        .transaction { $0.animation = nil }
      if !fullScreen, panelMounted || panelOpen {
        panel
          .frame(width: Size.mediaPanel)
          .shadow(color: .black.opacity(layout.overStage ? 0.18 : 0), radius: 24, x: -6)
          .offset(x: panelOpen ? 0 : Size.mediaPanel)
          .opacity(panelOpen ? 1 : 0)
          .allowsHitTesting(panelOpen)
          .accessibilityHidden(!panelOpen)
      }
    }
    .clipped()
    .overlay(alignment: .topTrailing) {
      if !fullScreen, !panelOpen {
        PanelButton(title: .loci("panel.expand")) { withAnimation(Motion.fold) { openPanel() } }
          .topCorner()
      }
    }
    .onChange(of: panelOpen, initial: true) { _, isOpen in
      if isOpen, !panelMounted { panelMounted = true }
    }
    .onGeometryChange(for: CGFloat.self, of: \.size.width) { width = $0 }
    .background(fullScreen ? Color.black : Palette.canvas)
    .focusable()
    .focusEffectDisabled()
    .focused($focused)
    .onKeyPress(.space) { handleKey { toggle() } }
    .onKeyPress(.leftArrow) { handleKey { player.skip(by: .seconds(-5)) } }
    .onKeyPress(.rightArrow) { handleKey { player.skip(by: .seconds(5)) } }
    .onKeyPress(characters: CharacterSet(charactersIn: "<,")) { _ in handleKey { player.slower() } }
    .onKeyPress(characters: CharacterSet(charactersIn: ">.")) { _ in handleKey { player.faster() } }
    .onKeyPress(characters: CharacterSet(charactersIn: "cC")) { press in
      guard !searching, press.modifiers.isEmpty, !isEpisode else { return .ignored }
      subtitlesShown.toggle()
      return .handled
    }
    .onKeyPress(characters: CharacterSet(charactersIn: "kK")) { press in
      guard !searching, press.modifiers.isEmpty, !points.isEmpty else { return .ignored }
      onlyKeyPoints.toggle()
      return .handled
    }
    .onKeyPress(characters: CharacterSet(charactersIn: "fF")) { press in
      if press.modifiers.contains(.command) {
        if !isEpisode {
          tab = .transcript
          openPanel()
        }
        searching.toggle()
        return .handled
      }
      guard !searching, press.modifiers.isEmpty, !isEpisode else { return .ignored }
      toggleFullScreen()
      return .handled
    }
    .onKeyPress(.escape) { handleEscape() }
    .subscribing(ItemMedia(item: item.id), into: $media)
    .subscribing(ItemJob(item: item.id), into: $job)
    .subscribing(NotesOn(content: .item(item.id)), into: $notes)
    .subscribing(ItemKeyPoints(item: item.id), into: $keyPoints)
    .task(id: item.id) { await open() }
    .task(id: playable + [adopted]) { await load() }
    .task(id: [points.compactMap(\.span?.start), [player.soundOnly ? .zero : .seconds(1)]]) { await drawFrames() }
    .onChange(of: playback) { player.only = onlyKeyPoints ? playback : nil }
    .onChange(of: onlyKeyPoints) { _, only in
      player.only = only ? playback : nil
      if only, case .jump(let start) = playback.step(at: player.time) { player.seek(to: start) }
    }
    .onDisappear {
      if adopted { nowPlaying?.left(item.id) } else { own.close() }
    }
  }

  @ViewBuilder private var stage: some View {
    let model = StageModel(
      item: item, player: player,
      timeline: Timeline(length: length, outline: media?.value?.outline, keyPoints: points), transcript: readable,
      subtitles: $subtitles, subtitlesShown: $subtitlesShown, menuOpen: $menuOpen, style: $style,
      onlyKeyPoints: points.isEmpty ? nil : $onlyKeyPoints, styling: styling, fullScreen: fullScreen,
      openStyle: { withAnimation(Motion.fold) { styleSubtitles() } }, toggle: toggle,
      toggleFullScreen: toggleFullScreen)
    if let preparing = PreparingStage.job(job?.value ?? nil, playable: player.canPlay) {
      PreparingStage(
        item: item, job: preparing,
        actions: .on(host, fixes: fixes, failed: showFailure, deletions: deletions, undoManager: undoManager))
    } else if onlyThere {
      OnlyThereStage(item: item)
    } else {
      VStack(spacing: 0) {
        if player.availability == .failed {
          Text(.loci("player.failed")).font(Typography.bodyEmphasis).padding(.top, Spacing.m)
        }
        if isEpisode {
          episode
        } else {
          VideoStage(model: model, trailingRoom: panelButtonRoom)
        }
      }
    }
  }

  private func handleKey(_ action: () -> Void) -> KeyPress.Result {
    guard !searching else { return .ignored }
    action()
    return .handled
  }

  private func handleEscape() -> KeyPress.Result {
    if searching {
      searching = false
      return .handled
    }
    if chosen != nil {
      chosen = nil
      return .handled
    }
    if fullScreen {
      toggleFullScreen()
      return .handled
    }
    return .ignored
  }

  private func toggleFullScreen() {
    withAnimation(Motion.fold) { fullScreen.toggle() }
    if standIns == nil, let window = NSApp.keyWindow {
      let isNativeFull = window.styleMask.contains(.fullScreen)
      if fullScreen != isNativeFull { window.toggleFullScreen(nil) }
    }
  }

  /// O-S4: another Mac's item that is not saved there plays only on that Mac.
  private var onlyThere: Bool {
    machineChoice?.link != nil && media?.value?.downloaded == false
  }

  private var fixes: JobFixes {
    JobFixes(host: host, openPlace: openPlace, browser: browser, failed: showFailure, changesAllowed: changesAllowed)
  }

  private var length: Duration {
    player.length ?? item.length ?? media?.value?.transcript?.segments.last?.end ?? .zero
  }

  private var readable: ReadableTranscript? {
    guard let transcript = media?.value?.transcript, !transcript.segments.isEmpty else { return nil }
    return ReadableTranscript(
      transcript: transcript, translations: media?.value?.translations ?? [],
      translating: media?.value?.translating, language: Locale.preferredLanguages.first)
  }

  private var panel: some View {
    VStack(spacing: 0) {
      if styling {
        SubtitleStylePanel(style: $style, mode: $subtitles) {
          withAnimation(Motion.fold) { styling = false }
        }
      } else {
        CompanionHeader(tab: $tab, tabs: tabs) {
          withAnimation(Motion.fold) {
            panelShown = false
            panelOver = false
          }
        }
        MediaTabContent(
          item: item, tab: tab, visited: visitedTabs, player: player, keyPoints: keyPoints?.value, frames: frames,
          notes: notes?.value ?? [], segments: readable?.segments ?? [], play: play(from:)
        ) {
          MediaTranscriptTab(
            readable: readable, chapters: media?.value?.outline?.chapters ?? [], keyPoints: playback.spans,
            notes: notes?.value ?? [], mode: subtitlesShown ? subtitles : .both, order: style.order, player: player,
            recognizing: recognizing, job: job?.value ?? nil, follow: $follow, chosen: $chosen, searching: $searching,
            actions: passageActions, play: player.seek, fix: { fixes.apply($0, to: item) },
            pauseJob: { send(PauseJob(item: item.id)) })
        }
        .onChange(of: tab, initial: true) { _, next in visitedTabs.insert(next) }
        .onChange(of: item.id) { _, _ in visitedTabs = [tab] }
      }
    }
    .background(Palette.canvas)
    .overlay(alignment: .leading) { Rectangle().fill(Palette.lineStrong).frame(width: Size.hairline) }
  }

  private var tabs: [(value: MediaTab, title: LocalizedStringResource)] { MediaTab.all(for: item) }

  private var points: [KeyPoint] { keyPoints?.value?.keyPoints?.points ?? [] }

  private var playback: KeyPointPlayback { KeyPointPlayback(points) }

  private func play(from start: Duration) {
    player.seek(to: start)
    play()
    follow.resume()
  }

  /// What plays is kept by the window, so it goes on after the page is left.
  private func play() {
    if let nowPlaying { nowPlaying.play(item, on: player) } else { player.play() }
  }

  private func toggle() {
    player.playing ? player.pause() : play()
  }

  private func send<C: Command>(_ command: C) {
    guard changesAllowed else { return }
    Task { _ = try? await host.run(command) }
  }

  /// The window plays this item with the player the page made earlier.
  private var adopted: Bool {
    nowPlaying?.player(of: item.id) != nil
  }

  private var episode: some View {
    EpisodePage(
      model: EpisodeModel(
        item: item, player: player, inBar: adopted, length: length,
        onlyKeyPoints: points.isEmpty ? nil : $onlyKeyPoints, transcript: readable,
        chapters: media?.value?.outline?.chapters ?? [], notes: notes?.value ?? [], mode: $subtitles,
        state: EpisodeState(
          transcript: readable != nil, translated: readable?.complete ?? false,
          translatable: media?.value?.translatable ?? false, job: job?.value ?? nil),
        actions: passageActions, toggle: toggle, play: play(from:), fix: { fixes.apply($0, to: item) },
        pauseJob: { send(PauseJob(item: item.id)) }, resumeJob: { send(RetryJob(item: item.id)) },
        cancelJob: { send(CancelJob(item: item.id)) }),
      follow: $follow, chosen: $chosen, searching: $searching,
      trailingRoom: panelButtonRoom)
  }

  /// Room the stage leaves at the right of its top bar for the button that brings the panel back.
  private var panelButtonRoom: CGFloat { layout.besideStage || layout.overStage ? 0 : Size.barControl + Spacing.xxs }

  private func styleSubtitles() {
    styling.toggle()
    if styling { openPanel() }
  }

  private func drawFrames() async {
    guard case .video = item.kind, !player.soundOnly, let asset = player.engine.currentItem?.asset else { return }
    await frames.draw(points.compactMap(\.span?.start), from: asset)
  }

  /// The share of speech recognized so far, while recognition runs.
  private var recognizing: Fraction? {
    guard let job = job?.value ?? nil, job.stage == .transcribe, case .running(let progress, _) = job.state else {
      return nil
    }
    return progress ?? Fraction(0)
  }

  private func passageActions(_ readable: ReadableTranscript) -> PassageActions {
    PassageActions(
      highlight: { range in
        guard let passage = readable.passage(range, of: item.id) else { return nil }
        return try? await host.run(AddNote(locator: passage.locator, excerpt: passage.excerpt)).id
      },
      note: .on(.item(item.id), host: host, changesAllowed: changesAllowed), changes: changesAllowed)
  }

  private var layout: MediaLayout {
    MediaLayout(width: width, panelShown: panelShown, panelOver: panelOver)
  }

  private func openPanel() {
    if MediaLayout(width: width, panelShown: true, panelOver: false).besideStage {
      panelShown = true
    } else {
      panelOver = true
    }
  }

  private func open() async {
    guard !opened else { return }
    opened = true
    let id = item.id
    let host = host
    if let initialTime {
      player.seek(to: initialTime)
    } else if !adopted, let state = try? await host.run(ReadReadingState(content: .item(id))),
      let time = state.position?.time
    {
      own.seek(to: time.start)
    }
    own.remember = { time in
      guard let span = try? TimeSpan(start: time) else { return }
      Task { _ = try? await host.run(SaveReadingPosition(content: .item(id), position: .item(id, .time(span)))) }
    }
    own.reachedEnd = { Task { _ = try? await host.run(MarkRead(content: .item(id))) } }
    own.refresh = {
      guard let playback = try? await host.run(ReadPlayback(item: id, refresh: true)) else { return nil }
      return await PlayerSource.of(playback, item: id, on: host)
    }
    if let moment = standIns?.moment { show(moment) } else { focused = true }
  }

  private func load() async {
    guard standIns == nil, !onlyThere, !adopted, let playback = try? await host.run(ReadPlayback(item: item.id)),
      let source = await PlayerSource.of(playback, item: item.id, on: host)
    else { return }
    own.load(source)
  }

  private var playable: [Bool] {
    [media?.value?.downloaded ?? false, (job?.value ?? nil)?.stage == .download]
  }

  /// Sets the page as a snapshot asks, synchronously marking scrolled-away state to avoid timing races.
  private func show(_ moment: MediaMoment) {
    if moment.playing {
      nowPlaying?.play(item, on: own)
      player.showPlaying()
    }
    chosen = moment.chosen
    menuOpen = moment.subtitleMenuOpen
    onlyKeyPoints = moment.onlyKeyPoints
    if moment.panelFolded { panelShown = false }
    styling = moment.styling
    fullScreen = moment.fullScreen
    if let panel = moment.panel { tab = panel }
    if moment.scrolledAway { follow.scrolledByHand() }
  }
}
