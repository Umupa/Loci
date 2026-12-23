import AppKit
import LociModel
import SwiftUI

/// The library: the link field, instant search, filter and sort controls over every item, and floating at its
/// foot the bulk selection bar and unified task dock. Pasting or dropping a link adds it too.
struct LibraryScreen: View {
  @Environment(\.host) private var host
  @Environment(\.changesAllowed) private var changesAllowed
  @Environment(\.openPlace) private var openPlace
  @Environment(\.browser) private var browser
  @Environment(\.covers) private var covers
  @Environment(\.choosePicture) private var choosePicture
  @Environment(\.undoManager) private var undoManager
  @Environment(\.takeIn) private var takeIn
  @Environment(\.deletions) private var deletions
  @Environment(\.standIns) private var standIns
  @Environment(\.openPage) private var openPage
  @Environment(\.flights) private var flights
  @Environment(\.webPictures) private var pictures
  let category: LibraryCategory?
  let chooseFiles: () -> Void
  let failed: (HostError) -> Void
  var libraryShown: () -> Void = {}
  @State private var feed: Feed<[Item]>?
  @State private var jobs: Feed<[Job]>?
  @State private var readingStates: Feed<[EntityID: ReadingState]>?
  @State private var picking: Feed<[EntityID: KeyPointPicking]>?
  @State private var follows: Feed<[FollowSummary]>?
  @State private var index = LibraryIndex()
  @State private var linkFocus = 0
  @State private var searchFocus = 0
  @State private var searchOpen = false
  @State private var searchText = ""
  @State private var searchHits: [SearchHit] = []
  @State private var filter = LibraryFilter.all
  @State private var sort = LibrarySort.added
  @State private var ascending = false
  @State private var taskDockOpen = false
  @State private var controlsWidth: CGFloat = 900
  @State private var selection = LibrarySelection()
  @State private var renaming: EntityID?
  @State private var didShow = false
  @AppStorage(LibraryPresentation.key) private var presentation = LibraryPresentation.gallery
  @AppStorage("sidebarShown") private var sidebarShown = true

  private var isFiltering: Bool {
    filter != .all || !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
  }

  private var dockShown: Bool {
    TaskDock.arrange(jobs: jobs?.value ?? [], picking: picking?.value ?? [:]) != nil
  }

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 0) {
        controls.padding(.bottom, presentation == .gallery ? 26 : 12)
        if !followed.isEmpty, !isFiltering {
          FollowRow(follows: followed, add: { linkFocus += 1 }, open: open, stop: stop)
            .padding(.bottom, 22)
            .transition(.opacity.combined(with: .move(edge: .top)))
        }
        if !index.items.isEmpty {
          LibraryEntries(
            items: index.items, itemsByID: index.itemsByID, jobs: index.jobsByItem, progress: index.progress,
            chosen: selection.chosen, renaming: renaming, click: { click($0, in: index.items) },
            actions: cardActions, menu: { menu(for: $0, space: nil) },
            menuWithSpace: { menu(for: $0, space: $1) }, renamed: rename,
            presentation: presentation, snippets: index.snippets,
            sort: sort, ascending: ascending, onSort: toggleSort)
        } else if feed != nil {
          LibraryEmptyState(category: category, filtering: isFiltering, reset: resetFilters)
        }
      }
      .padding(.horizontal, 28)
      .padding(.top, sidebarShown ? 22 : 46)
      .padding(.bottom, 28)
    }
    .id(category)
    .transaction(value: category) { $0.animation = nil }
    .animation(Motion.fold, value: sidebarShown)
    .safeAreaInset(edge: .bottom, spacing: 0) {
      Color.clear.frame(height: bottomInset)
    }
    .defaultScrollAnchor(standIns?.galleryAtEnd == true ? .bottom : .top)
    .scrollIndicators(.automatic)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(Palette.canvas)
    .overlay {
      if taskDockOpen {
        Color.clear
          .contentShape(Rectangle())
          .onTapGesture { taskDockOpen = false }
      }
    }
    .overlay(alignment: .bottom) {
      VStack(spacing: 10) {
        if selection.chosen.count >= 2 {
          BulkActionBar(
            count: selection.chosen.count,
            delete: { delete(Array(selection.chosen)) },
            clear: { selection.clear() }
          )
          .transition(.move(edge: .bottom).combined(with: .opacity))
        }
        if let deletion = deletions?.latest {
          DeletedNotice(words: deletion.words) { deletions?.undo() }
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
        TaskDock(
          jobs: jobs?.value ?? [], items: index.allItemsByID, actions: cardActions,
          picking: picking?.value ?? [:], keyPointActions: keyPointActions, externalOpen: $taskDockOpen)
      }
      .padding(.bottom, 20)
    }
    .animation(Motion.standard, value: deletions?.latest)
    .animation(Motion.standard, value: followed.isEmpty)
    .animation(Motion.standard, value: selection.chosen.count >= 2)
    .background(WindowKeys(whileTyping: true, handle: key))
    .navigationTitle(category.map { Text(Messages.name(of: $0)) } ?? Text(.loci("sidebar.library")))
    .acceptingDrops()
    .subscribing(AllItems(), into: $feed)
    .subscribing(AllJobs(), into: $jobs)
    .subscribing(AllReadingStates(), into: $readingStates)
    .subscribing(AllKeyPointPicking(), into: $picking)
    .subscribing(AllFollows(), into: $follows)
    .onAppear {
      rebuildIndex()
      guard !didShow else { return }
      didShow = true
      libraryShown()
    }
    .onChange(of: feed?.value) { rebuildIndex() }
    .onChange(of: jobs?.value) { index.updateJobs(jobs?.value ?? []) }
    .onChange(of: readingStates?.value) { rebuildIndex() }
    .onChange(of: category) { rebuildIndex() }
    .onChange(of: filter) { rebuildIndex() }
    .onChange(of: sort) { rebuildIndex() }
    .onChange(of: ascending) { rebuildIndex() }
    .onChange(of: searchText) { rebuildIndex() }
    .onChange(of: searchHits) { rebuildIndex() }
    .onChange(of: index.itemIDs) { selection.keep(index.itemIDs) }
    .task(id: searchText) { await runSearch(searchText) }
    .task(id: deletions?.latest) {
      guard let deletion = deletions?.latest else { return }
      try? await Task.sleep(for: .seconds(6))
      if !Task.isCancelled { deletions?.settle(deletion) }
    }
  }

  private var bottomInset: CGFloat {
    if dockShown { return TaskDock.room }
    if selection.chosen.count >= 2 { return 64 }
    return 0
  }

  private var controls: some View {
    let tight = controlsWidth < 560
    return HStack(spacing: tight ? Spacing.xs : Spacing.s) {
      LinkField(category: category, add: add, chooseFiles: chooseFiles, focusRequest: linkFocus, compact: tight)
      LibrarySearchBar(
        text: $searchText, open: $searchOpen, matchCount: index.items.count, focusRequest: searchFocus)
      LibraryFilterSortControls(
        filter: $filter, sort: $sort, ascending: $ascending, compact: controlsWidth < 740)
      PresentationPicker(selection: $presentation)
    }
    .onGeometryChange(for: CGFloat.self) {
      $0.size.width
    } action: {
      controlsWidth = $0
    }
  }

  private func rebuildIndex() {
    index.rebuild(
      allItems: feed?.value ?? [],
      jobs: jobs?.value ?? [],
      states: readingStates?.value ?? [:],
      category: category,
      filter: filter,
      sort: sort,
      ascending: ascending,
      searchText: searchText,
      hits: searchHits)
  }

  private func runSearch(_ raw: String) async {
    let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else {
      if !searchHits.isEmpty { searchHits = [] }
      return
    }
    try? await Task.sleep(for: .milliseconds(180))
    guard !Task.isCancelled else { return }
    let hits = (try? await host.run(Search(text: trimmed, limit: 50))) ?? []
    if !Task.isCancelled { searchHits = hits }
  }

  private func toggleSort(_ column: LibrarySort) {
    if sort == column {
      ascending.toggle()
    } else {
      sort = column
      ascending = column.defaultAscending
    }
  }

  private func resetFilters() {
    filter = .all
    searchText = ""
    searchOpen = false
    searchHits = []
  }

  /// The follows of this page's kind: channels over videos, shows over podcasts.
  private var followed: [FollowSummary] {
    switch category {
    case .video: (follows?.value ?? []).filter(\.follow.source.isChannel)
    case .audio: (follows?.value ?? []).filter { !$0.follow.source.isChannel }
    case .article, .book, nil: []
    }
  }

  /// The follow's picture grows into its page.
  private func open(_ follow: Follow) {
    let rounding = FollowFace.rounding(follow.source.isChannel)
    flights?.launch(
      follow.picture.flatMap { pictures?.image(of: $0) }, from: .follow(follow.id), to: .followHead(follow.id),
      rounding: (rounding, rounding))
    openPage(.follow(follow.id))
  }

  private func stop(_ follow: Follow) {
    run { () async throws(HostError) in
      let stopped = try await host.run(StopFollowing(follow.id))
      deletions?.happened(.loci("follow.stopped"), action: .loci("follow.stop"), undoManager: undoManager) {
        run { () async throws(HostError) in _ = try await host.run(RestoreFollowing(stopped)) }
      }
    }
  }

  private var actions: ItemActions {
    ItemActions(
      rename: { renaming = $0.id }, changeCover: changeCover, delete: delete,
      freeSpace: { item in run { () async throws(HostError) in _ = try await host.run(FreeMediaSpace(item: item.id)) }
      },
      saveLocally: { item in
        run { () async throws(HostError) in _ = try await host.run(SaveMediaLocally(item: item.id)) }
      })
  }

  private func menu(for item: Item, space: ItemSpace?) -> ItemMenu {
    let quiet = !CardState(index.jobsByItem[item.id]).isBusy
    return ItemMenu(item: item, acted: selection.acted(on: item.id), actions: actions, space: quiet ? space : nil)
  }

  private var cardActions: CardActions {
    CardActions(
      pause: { item in run { () async throws(HostError) in _ = try await host.run(PauseJob(item: item.id)) } },
      resume: { item in run { () async throws(HostError) in _ = try await host.run(RetryJob(item: item.id)) } },
      cancel: { delete([$0.id]) }, fix: act,
      dismiss: { item in run { () async throws(HostError) in _ = try await host.run(CancelJob(item: item.id)) } })
  }

  private var keyPointActions: KeyPointDockActions {
    KeyPointDockActions.on(host, failed: ShowFailure(action: failed))
  }

  private func click(_ item: EntityID, in items: [Item]) {
    let click = LibrarySelection.Click(event: NSApp.currentEvent)
    if selection.click(item, click, in: items.map(\.id)) {
      openPage(.item(item))
    }
  }

  /// ⌘F opens search; ⌘⌫ deletes chosen items; Escape dismisses dock, search, or selection.
  private func key(_ event: NSEvent) -> Bool {
    let modifiers = KeyMonitor.modifiers(of: event)
    if modifiers == .command, event.charactersIgnoringModifiers?.lowercased() == "f" {
      withAnimation(Motion.quick) { searchOpen = true }
      searchFocus += 1
      return true
    }
    if event.charactersIgnoringModifiers == "\u{1B}" {
      if taskDockOpen {
        taskDockOpen = false
        return true
      }
      if searchOpen || !searchText.isEmpty {
        searchText = ""
        withAnimation(Motion.quick) { searchOpen = false }
        return true
      }
      if !selection.chosen.isEmpty {
        selection.clear()
        return true
      }
      return false
    }
    guard !KeyMonitor.isTyping(into: event.window?.firstResponder), !selection.chosen.isEmpty else { return false }
    if event.specialKey == .delete, modifiers == .command, changesAllowed {
      delete(Array(selection.chosen))
      return true
    }
    return false
  }

  private func act(_ fix: JobLine.Fix, on item: Item) {
    JobFixes(
      host: host, openPlace: openPlace, browser: browser, failed: ShowFailure(action: failed),
      changesAllowed: changesAllowed
    ).apply(fix, to: item)
  }

  private func add(_ link: URL) {
    takeIn?.link(link)
  }

  private func rename(_ item: Item, to title: String?) {
    renaming = nil
    guard let title else { return }
    run { () async throws(HostError) in _ = try await host.run(RenameItem(item: item.id, title: title)) }
  }

  private func changeCover(_ item: Item) {
    run { () async throws(HostError) in
      guard let picture = await choosePicture() else { return }
      _ = try await host.run(SetCover(item: item.id, upload: try await host.upload(LocalFile(picture))))
      covers?.invalidate(item.id)
    }
  }

  private func delete(_ items: [EntityID]) {
    run { () async throws(HostError) in
      _ = try await host.run(DeleteItems(items))
      deleted(items.count)
    }
  }

  private func deleted(_ count: Int) {
    selection.clear()
    deletions?.happened(count, undoManager: undoManager) {
      run { () async throws(HostError) in _ = try await host.run(RestoreDeleted()) }
    }
  }

  private func run(_ work: @escaping @MainActor () async throws(HostError) -> Void) {
    Task {
      do throws(HostError) {
        try await work()
      } catch {
        failed(error)
      }
    }
  }
}

extension EnvironmentValues {
  /// The window's built-in browser.
  @Entry var browser: BrowserSession?
}
