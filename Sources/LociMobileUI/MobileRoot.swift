import LociModel
import SwiftUI

/// The mobile library interface for a paired Mac: browse and search the library, read articles, papers, and books
/// with highlights and notes, listen to podcasts, and switch or manage paired Macs.
///
/// It talks to `host`, and to `machines` only to change how a Mac is reached or to forget it; `macs` are every
/// paired Mac, which `choose` shows instead and `pairAnother` adds to. While the Mac's link is not `.connected`,
/// what the host kept stays readable and a bar at the foot says the Mac is offline; hand over the Mac again as its
/// link changes. Items kept on this device for offline reading and listening live in `offline`.
public struct MobileRoot: View {
  @Environment(\.waitingLinks) private var waitingLinks
  let host: any LociModel.Host
  let mac: MacState
  let macs: [MacState]
  let control: MacControl
  @State private var shell: MobileShell
  @State private var listening: Listening
  @State private var downloads: Downloads?

  public init(
    host: any LociModel.Host, mac: PairedMachine, macs: [PairedMachine], machines: any PairedMachines,
    choose: @escaping (MachineID) -> Void, pairAnother: @escaping () -> Void, offline: any OfflineShelf
  ) {
    self.host = host
    self.mac = MacState(machine: mac.machine, link: mac.link, reach: mac.reach)
    self.macs = macs.map { MacState(machine: $0.machine, link: $0.link, reach: $0.reach) }
    control = MacControl(
      setReach: { reach, id in Task { await machines.setReach(reach, for: id) } },
      remove: { id in Task { await machines.remove(id) } }, choose: choose, pairAnother: pairAnother,
      relayURL: { id in await machines.relayURL(for: id) },
      setRelayURL: { (url, id) async throws(HostError) -> URL? in
        try await machines.setRelayURL(url, for: id)
      })
    _shell = State(initialValue: MobileShell())
    _listening = State(initialValue: Listening(host: host))
    _downloads = State(initialValue: Downloads(host: host, shelf: offline))
  }

  /// For a gallery of its screens: opens on the library as `look` says, with `others` paired after this Mac. Items
  /// show as kept on the device when `offline` says so. Changing how a Mac is reached, forgetting it, choosing or
  /// pairing one does nothing.
  public init(
    host: any LociModel.Host, mac: Machine, link: LociModel.Link, reach: Reach = .automatic,
    others: [PairedMachine] = [], look: MobileLook = MobileLook(), offline: (any OfflineShelf)? = nil
  ) {
    self.host = host
    self.mac = MacState(machine: mac, link: link, reach: reach)
    macs = [self.mac] + others.map { MacState(machine: $0.machine, link: $0.link, reach: $0.reach) }
    control = .none
    let shell = MobileShell()
    shell.reading = look.reading.flatMap { Opening($0) }
    shell.listenOpen = look.listening != nil && look.listenOpen
    shell.libraryQuery = look.searching ?? ""
    shell.openNote = look.openNote
    shell.hubOpen = look.hubOpen || look.macOpen
    shell.macDetails = look.macOpen ? mac.id : nil
    _shell = State(initialValue: shell)
    let listening = Listening(host: host)
    if let episode = look.listening {
      if look.listenWaiting { listening.show(episode) } else { listening.show(episode, at: look.listenedTo) }
    }
    _listening = State(initialValue: listening)
    _downloads = State(initialValue: offline.map { Downloads(host: host, shelf: $0) })
  }

  public var body: some View {
    GeometryReader { proxy in
      let showsFoot = mac.isOffline || waitingLinks.summary != nil || listening.item != nil
      let insets = ChromeInsets(
        top: proxy.safeAreaInsets.top, bottom: proxy.safeAreaInsets.bottom, showsFoot: showsFoot)
      let layout = MobileLayout(width: proxy.size.width + proxy.safeAreaInsets.leading + proxy.safeAreaInsets.trailing)
      Group {
        if layout.isSplit {
          SplitFrame(insets: insets, layout: layout)
        } else {
          MobileFrame(insets: insets)
        }
      }
      .environment(\.mobileLayout, layout)
    }
    .focusedSceneValue(\.mobileTarget, MobileTarget(shell: shell))
    .environment(shell)
    .environment(\.host, host)
    .environment(\.mac, mac)
    .environment(\.pairedMacs, macs)
    .environment(\.macControl, control)
    .environment(\.listening, listening)
    .environment(\.downloads, downloads)
    .phoneAppearance()
    .onChange(of: shell.listenRequest) { _, request in
      guard case .listen(let item, let place) = request else { return }
      Task { await listening.listen(to: item, at: place) }
    }
  }
}

/// The library on a narrow window, with the top bar, bottom status bars, and reading or podcast sheets over it.
private struct MobileFrame: View {
  let insets: ChromeInsets

  var body: some View {
    ZStack {
      Backdrop()
      LibraryPage()
        .ignoresSafeArea()
      EdgeFades(insets: insets)
      VStack(spacing: 0) {
        TopBar()
        Spacer(minLength: 0)
        MobileFoot()
      }
      .padding(.horizontal, Metrics.gutter)
      MobileOverlays()
    }
    .environment(\.chromeInsets, insets)
  }
}

/// Wide-window layout: the library column on the left and the open reading pane on the right, with the podcast
/// player able to rise over both.
private struct SplitFrame: View {
  @Environment(MobileShell.self) private var shell
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  let insets: ChromeInsets
  let layout: MobileLayout

  var body: some View {
    ZStack {
      HStack(spacing: 0) {
        ZStack {
          Backdrop()
          LibraryPage()
            .ignoresSafeArea()
          EdgeFades(insets: insets)
          VStack(spacing: 0) {
            TopBar()
            Spacer(minLength: 0)
            MobileFoot()
          }
          .padding(.horizontal, Metrics.gutter)
        }
        .frame(width: layout.sidebar)
        Rectangle()
          .fill(Ink.line)
          .frame(width: Metrics.hairline)
          .ignoresSafeArea()
        ZStack {
          Backdrop()
          if let reading = shell.reading {
            ReadingView(opening: reading)
              .id(reading)
          } else {
            Image(systemName: "books.vertical")
              .font(.system(size: 32, weight: .ultraLight))
              .foregroundStyle(Ink.inkFaint)
              .accessibilityHidden(true)
          }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
      }
      if shell.listenOpen {
        ListenPage()
          .transition(.move(edge: .bottom))
          .zIndex(3)
      }
    }
    .environment(\.chromeInsets, insets)
    .animation(Motion.glide(reduced: reduceMotion), value: shell.listenOpen)
  }
}

private struct MobileFoot: View {
  @Environment(\.mac) private var mac
  @Environment(\.listening) private var listening
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    VStack(spacing: 0) {
      if listening?.item != nil {
        MiniPlayer()
          .transition(.move(edge: .bottom).combined(with: .opacity))
      }
      WaitingLinksBar()
      if let mac, mac.isOffline {
        OfflineBar(mac: mac)
      }
    }
    .animation(Motion.glide(reduced: reduceMotion), value: listening?.item?.id)
  }
}

private struct MobileOverlays: View {
  @Environment(MobileShell.self) private var shell
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    ZStack {
      if let reading = shell.reading {
        ReadingView(opening: reading)
          .id(reading)
          .swipesBack { shell.reading = nil }
          .transition(.move(edge: .trailing))
          .zIndex(1.5)
      }
      if shell.listenOpen {
        ListenPage()
          .transition(.move(edge: .bottom))
          .zIndex(3)
      }
    }
    .animation(Motion.glide(reduced: reduceMotion), value: shell.reading)
    .animation(Motion.glide(reduced: reduceMotion), value: shell.listenOpen)
  }
}

/// How the interface starts in a gallery of its screens: an item being read, a podcast playing, a search query, an
/// open highlight note, or the device hub open.
public struct MobileLook {
  /// An article, paper, or book open in the reader.
  public var reading: Item?
  /// A podcast in the player, `listenedTo` into it; the player open over everything when `listenOpen`.
  public var listening: Item?
  public var listenedTo: Duration = .zero
  public var listenOpen = false
  /// The episode in the player before the Mac has said where it was left.
  public var listenWaiting = false
  /// Words in the library's search.
  public var searching: String?
  /// A highlight of the article being read, open over it.
  public var openNote: EntityID?
  public var hubOpen: Bool
  /// The Mac's detail sheet up over the hub.
  public var macOpen: Bool

  public init(
    reading: Item? = nil, listening: Item? = nil, listenedTo: Duration = .zero, listenOpen: Bool = false,
    listenWaiting: Bool = false, searching: String? = nil, openNote: EntityID? = nil, hubOpen: Bool = false,
    macOpen: Bool = false
  ) {
    self.reading = reading
    self.listening = listening
    self.listenedTo = listenedTo
    self.listenOpen = listenOpen
    self.listenWaiting = listenWaiting
    self.searching = searching
    self.openNote = openNote
    self.hubOpen = hubOpen
    self.macOpen = macOpen
  }
}
