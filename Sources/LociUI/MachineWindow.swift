import LociModel
import SwiftUI
import UniformTypeIdentifiers

/// One Mac's data in the window: the sidebar, and whatever it has selected.
struct MachineWindow: View {
  @Environment(\.host) private var host
  @Environment(\.machineChoice) private var machineChoice
  @Environment(\.changesAllowed) private var changesAllowed
  @Environment(\.openedFiles) private var openedFiles
  @Environment(\.standIns) private var standIns
  @Environment(\.reducesMotion) private var reducesMotion
  @State private var window = WindowState()
  @State private var restored = false
  @State private var knownItemIDs: Set<EntityID>?
  @State private var frontCategory: LibraryCategory?
  @State private var standInListeningItems: [Item] = []
  @State private var health: Feed<Health>?
  @State private var dialogs = Dialogs()
  @State private var covers = Covers()
  @State private var itemPages = ItemPageCache()
  @State private var deletions = Deletions()
  @State private var webPictures = WebPictures()
  @State private var flights = Flights()
  @State private var browser: BrowserSession
  @State private var nowPlaying = NowPlaying()
  @State private var windowActions = WindowActionBox()
  @AppStorage(PaneWidth.sidebar.key) private var storedSidebarWidth = Double(PaneWidth.sidebar.ideal)
  @State private var draggedSidebarWidth: Double?
  @AppStorage("sidebarShown") private var sidebarPreferred = true
  @State private var fit = PaneFit.sidebar
  @State private var width = CGFloat.infinity
  private let libraryShown: () -> Void
  private let memory: WindowMemory

  /// Opens where `memory` says the window was last, and keeps it told of every move.
  init(libraryShown: @escaping () -> Void = {}, memory: WindowMemory, browser: BrowserSession = BrowserSession()) {
    self.libraryShown = libraryShown
    self.memory = memory
    _browser = State(initialValue: browser)
  }

  var body: some View {
    windowActions.openPageHandler = { window.pages.append($0) }
    windowActions.openPlaceHandler = { window = window.going(to: $0) }
    windowActions.showFailureHandler = { dialogs.failure = $0 }
    windowActions.attachHandler = { dialogs.importing = true }
    return sharing(following)
  }

  /// The window and what it keeps up with.
  private var following: some View {
    windowed
      .background {
        WindowItemsSync(
          frontID: frontItemID, listeningID: standIns?.listening, itemPages: itemPages, itemIDs: $knownItemIDs,
          frontCategory: $frontCategory, listeningItems: $standInListeningItems)
      }
      .subscribing(HealthReport(), into: $health)
      .onAppear(perform: restore)
      .task { await openModelSetup() }
      .onChange(of: openedFiles?.waiting, initial: true) { openBooks() }
      .onChange(of: window) { memory.remember(window) }
      .onChange(of: knownItemIDs) { _, items in
        if let items { window = window.keeping(items: items) }
      }
      .onChange(of: health?.value?.readingStateLost) { _, lost in
        if lost == true { dialogs.readingStateLost = true }
      }
      .focusedSceneValue(\.navigator, navigator)
      .dialogs($dialogs, host: host)
  }

  /// What every view in the window can reach.
  private func sharing(_ content: some View) -> some View {
    content
      .modifier(
        WindowShared(
          covers: covers, itemPages: itemPages, deletions: deletions, pictures: webPictures, flights: flights,
          followCardLink: dialogs.following)
      )
      .environment(\.browser, browser)
      .environment(\.nowPlaying, nowPlaying)
      .environment(\.showFailure, windowActions.showFailure)
      .takingIn(takeIn)
      .lociAppearance()
  }

  /// The layout with what floats over it and the window's own buttons and keys.
  private var windowed: some View {
    layout
      .overlay { FlightLayer() }
      .overlay { WindowFloating(dialogs: $dialogs) { window = window.opening(.item($0)) } }
      .animation(Motion.standard, value: dialogs.intake)
      .background(WindowButtons(leading: Size.windowButtonsLeading))
      .background(WindowKeys(whileTyping: true, handle: key))
      .background(BackGestures(back: goBack))
      .toolbar(removing: .title)
      .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
      .tint(Palette.Marked.fill)
      .frame(minWidth: Size.windowMinimum.width, minHeight: Size.windowMinimum.height)
  }

  /// The sidebar on the window itself, beside the card the place and the pages over it sit on, and under that card
  /// the play bar while something plays.
  private var layout: some View {
    HStack(spacing: 0) {
      if sidebarShown { sidebar.transition(.move(edge: .leading).combined(with: .opacity)) }
      VStack(spacing: Size.cardInset) {
        pages
          .nowPlaying(nowPlaying, items: standInListeningItems, front: window.pages.last?.itemID) {
            window = window.opening($0)
          }
          .pageCard()
        PlayingBar(nowPlaying: nowPlaying, front: window.pages.last?.itemID) { window = window.opening($0) }
      }
      .padding([.vertical, .trailing], Size.cardInset)
      .padding(.leading, sidebarShown ? 0 : Size.cardInset)
    }
    .onGeometryChange(for: CGFloat.self) {
      $0.size.width
    } action: {
      width = $0
    }
    .onChange(of: width) { refit() }
    .onChange(of: reading) { refit() }
    .overlayPreferenceValue(WindowCornerItems.self, alignment: .topLeading) { placeButtons in
      HStack(spacing: Spacing.xxs) {
        if !sidebarShown { SidebarToggle(shown: false, toggle: toggleSidebar) }
        ForEach(WindowCornerItem.row(back: cornerBack, place: placeButtons, pagesOver: !window.pages.isEmpty)) {
          WindowCornerButton(button: $0)
        }
      }
      .padding(.leading, sidebarShown ? sidebarWidth + Spacing.s : Size.sidebarToggleLeading)
      .padding(.top, Size.windowBarCenterY - Size.iconButton / 2)
    }
    .ignoresSafeArea(edges: .top)
    .background(Palette.shell)
    .peekingLinks()
    .environment(\.openPage, windowActions.openPage)
    .environment(\.openPlace, windowActions.openPlace)
  }

  private var pages: some View {
    PageStack(pages: $window.pages) {
      PlaceScreen(
        place: window.place, browser: browser, chooseFiles: windowActions.attach, failed: windowActions.failed,
        libraryShown: libraryShown
      )
      .environment(\.openPlace, openPlace)
      .environment(\.showSettings, ShowSettings { window = window.showing($0) })
      .environment(\.settingsInSidebar, sidebarShown)
    } destination: { page in
      PageScreen(page: page).environment(\.openPlace, openPlace)
    }
    .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
    .environment(\.topBarLeading, topBarLeading)
  }

  /// Where a page's top bar starts: past the window's own buttons while the sidebar is away, and past back.
  private var topBarLeading: CGFloat {
    let back = cornerBack == nil ? 0 : Size.iconButton + Spacing.xxs
    return (sidebarShown ? 0 : Size.sidebarHiddenLeading - Size.cardInset) + back
  }

  /// Goes back one step; `nil` where there is nowhere to go back to.
  private var goBack: (@MainActor () -> Void)? {
    guard let back = window.back else { return nil }
    return { window = back }
  }

  /// Back in the window's corner: in settings with the sidebar showing, the sidebar's head is the way out instead.
  private var cornerBack: (@MainActor () -> Void)? {
    inSettings && sidebarShown && window.pages.isEmpty ? nil : goBack
  }

  private var inSettings: Bool {
    if case .settings = window.place { true } else { false }
  }

  private func toggleSettings() {
    if inSettings, let back = window.back { window = back } else { window = window.openingSettings }
  }

  private var sidebar: some View {
    VStack(spacing: 0) {
      SidebarToggle(shown: true, toggle: toggleSidebar)
        .frame(maxWidth: .infinity, minHeight: Size.trafficLights, alignment: .trailing)
        .padding(.trailing, Spacing.xs)
      Sidebar(place: placeBinding)
      SidebarFoot(
        place: window.place, toggleSettings: toggleSettings, show: { window = window.showing($0) },
        health: health?.value)
    }
    .animation(reducesMotion ? nil : Motion.standard, value: inSettings)
    .frame(width: sidebarWidth)
    .overlay(alignment: .trailing) {
      PaneResizer(pane: .sidebar, width: sidebarWidthBinding) { committed in
        storedSidebarWidth = committed
        draggedSidebarWidth = nil
      }
    }
  }

  private var currentSidebarWidth: Double {
    draggedSidebarWidth ?? storedSidebarWidth
  }

  private var sidebarWidthBinding: Binding<Double> {
    Binding(get: { currentSidebarWidth }, set: { draggedSidebarWidth = $0 })
  }

  private var sidebarWidth: CGFloat { PaneWidth.sidebar.clamped(currentSidebarWidth) }

  private var sidebarShown: Bool { fit.shows(sidebarPreferred) }

  private func toggleSidebar() {
    withAnimation(Motion.fold) { sidebarPreferred = fit.toggle(sidebarPreferred) }
  }

  /// An item is open, with the panel beside it.
  private var reading: Bool {
    !window.pages.isEmpty
  }

  private func refit() {
    var next = fit
    next.fit(width: width, crowded: reading)
    guard next != fit else { return }
    withAnimation(Motion.fold) { fit = next }
  }

  private var openPlace: OpenPlace {
    windowActions.openPlace
  }

  /// The place the sidebar shows as chosen: an item open over the library chooses its category.
  private var placeBinding: Binding<Place> {
    Binding(get: { shownPlace }, set: { window = WindowState(place: $0) })
  }

  private var frontItemID: EntityID? {
    guard case .library = window.place, case .item(let id)? = window.pages.last else { return nil }
    return id
  }

  private var shownPlace: Place {
    guard let frontCategory, frontItemID != nil else { return window.place }
    return .library(frontCategory)
  }

  private var navigator: Navigator {
    Navigator(
      showLibrary: { window = WindowState(place: .library(nil)) },
      showSettings: { window = window.openingSettings },
      toggleSidebar: toggleSidebar,
      goBack: goBack,
      addFile: changesAllowed ? { dialogs.importing = true } : nil,
      pasteLink: linkPaste.map { paste in { _ = paste() } })
  }

  private func key(_ event: NSEvent) -> Bool {
    if inSettings, window.pages.isEmpty, event.keyCode == Self.escape,
      !KeyMonitor.isTyping(into: event.window?.firstResponder), let back = window.back
    {
      window = back
      return true
    }
    if window.place == .browser, window.pages.isEmpty,
      browser.handle(event, closeWindow: { event.window?.performClose(nil) })
    {
      return true
    }
    guard !KeyMonitor.isTyping(into: event.window?.firstResponder), LinkPasteKey.isPaste(event) else { return false }
    return pasteInvite() || linkPaste?() == true
  }

  /// What ⌘V does with a link where the window takes one.
  private var linkPaste: (@MainActor () -> Bool)? {
    takesLinks ? pasteLink : nil
  }

  /// The library takes a pasted link, but not a page opened over it, and not while the Mac behind the window
  /// is offline.
  private var takesLinks: Bool {
    guard window.pages.isEmpty, changesAllowed else { return false }
    switch window.place {
    case .library: return true
    case .browser, .settings: return false
    }
  }

  /// Pairs with the Mac whose invite link is on the pasteboard. Whether there was one.
  private func pasteInvite() -> Bool {
    guard let accept = machineChoice?.acceptInvite, let text = NSPasteboard.general.string(forType: .string),
      let invite = Invite(pasted: text)
    else { return false }
    accept(invite)
    return true
  }

  /// Takes in the link on the pasteboard, staying on the page. Whether there was one.
  private func pasteLink() -> Bool {
    guard let url = PastedLink.on(.general) else { return false }
    takeIn.link(url)
    return true
  }

  private var takeIn: TakeIn {
    TakeIn(
      host: host, ask: { dialogs.intake = $0 }, follow: { dialogs.following = $0 }, failed: { dialogs.failure = $0 })
  }

  /// Takes in the books the Finder opened with Loci and opens the last one.
  private func openBooks() {
    guard changesAllowed, let files = openedFiles?.take().filter(Dropped.isBook), !files.isEmpty else { return }
    Task {
      for file in files {
        do throws(HostError) {
          let book = try await takeIn.book(file)
          window = window.opening(book.id)
        } catch {
          dialogs.failure = error
        }
      }
    }
  }

  private func openModelSetup() async {
    guard let access = await host.modelSettingsAccess(), await access.needsModelSetup(),
      !Task.isCancelled, window == WindowState()
    else { return }
    window = WindowState(place: .settings(.models))
  }

  /// Opens where the window was last, unless that was an item deleted since; the list of items may arrive
  /// before or after.
  private func restore() {
    guard !restored else { return }
    restored = true
    let recalled = memory.recall()
    window = knownItemIDs.map(recalled.keeping(items:)) ?? recalled
    dialogs.following = standIns?.followCard
  }
}

extension MachineWindow {
  fileprivate static let escape: UInt16 = 53
}

/// Watches `AllItems` outside `MachineWindow`'s body so single-item updates never rebuild the window or `PageStack`.
private struct WindowItemsSync: View {
  let frontID: EntityID?
  let listeningID: EntityID?
  let itemPages: ItemPageCache
  @Binding var itemIDs: Set<EntityID>?
  @Binding var frontCategory: LibraryCategory?
  @Binding var listeningItems: [Item]
  @State private var items: Feed<[Item]>?

  var body: some View {
    Color.clear
      .frame(width: 0, height: 0)
      .allowsHitTesting(false)
      .accessibilityHidden(true)
      .subscribing(AllItems(), into: $items)
      .onChange(of: items?.value, initial: true) { sync() }
      .onChange(of: frontID, initial: true) { sync() }
      .onChange(of: listeningID, initial: true) { sync() }
  }

  private func sync() {
    guard let all = items?.value else { return }
    itemPages.syncItems(all)
    let ids = Set(all.map(\.id))
    if itemIDs != ids { itemIDs = ids }
    let category = frontID.flatMap { id in all.first { $0.id == id }.flatMap { LibraryCategory($0.kind) } }
    if frontCategory != category { frontCategory = category }
    if let listeningID {
      let matched = all.filter { $0.id == listeningID }
      if listeningItems != matched { listeningItems = matched }
    } else if !listeningItems.isEmpty {
      listeningItems = []
    }
  }
}
