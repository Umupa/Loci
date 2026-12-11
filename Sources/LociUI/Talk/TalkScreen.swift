import LociModel
import SwiftUI

/// A home's conversation, the main one where the window opens or a project's, among lanes of panels laid out
/// as the person left them on this Mac. A link or a file dropped anywhere on it goes into the library.
struct TalkScreen: View {
  @Environment(\.openPage) private var openPage
  @Environment(\.peekLink) private var peekLink
  @Environment(\.host) private var host
  @Environment(\.locale) private var locale
  @Environment(\.reducesMotion) private var reduceMotion
  @Environment(\.changesAllowed) private var changesAllowed
  @Environment(\.homeSwitch) private var homeSwitch
  let home: Home
  /// The project's panels pinned to the chat, by name.
  var pinned: Set<String> = []
  let focusRequest: Int
  let attach: () -> Void
  let opened: (WindowState) -> Void
  let failed: (HostError) -> Void
  let visit: ConversationVisit
  /// Whether the person left the panels showing.
  @Binding var columnPreferred: Bool
  @AppStorage private var storedLayout: Data
  @State private var draft: PassageDraft?
  @State private var newPanel: NewPanel?
  @State private var fill: ComposerFill?
  @State private var working = false
  /// The board's slots and refreshing flags, separated from readings and marks so source ticks skip board passes.
  @State private var boardContent: PanelBoardContent?
  /// The names of Loci's panels currently in the column, used to detect arrivals and settle pending requests.
  @State private var panelNames: Set<String>?
  /// The panels that came after the column was first shown, by name.
  @State private var freshPanels: Set<String> = []
  @State private var panelActions = PanelActions.placeholder()
  @State private var conversationBridge = ConversationBridge()
  @State private var readingsStore = PanelReadingsStore()
  @State private var marksStore = PanelMarksStore()
  @State private var historyCache = SourceHistoryCache()

  /// The chat keeps its layout as it always did; each project keeps its own.
  init(
    home: Home, pinned: Set<String> = [], focusRequest: Int, attach: @escaping () -> Void,
    opened: @escaping (WindowState) -> Void, failed: @escaping (HostError) -> Void, visit: ConversationVisit,
    columnPreferred: Binding<Bool>
  ) {
    self.home = home
    self.pinned = pinned
    self.focusRequest = focusRequest
    self.attach = attach
    self.opened = opened
    self.failed = failed
    self.visit = visit
    _columnPreferred = columnPreferred
    _storedLayout = AppStorage(wrappedValue: Data(), TalkLayoutCache.key(for: home))
  }

  var body: some View {
    let _ = syncActions()
    let currentLayout = TalkLayoutCache.shared.decode(storedLayout)
    let layoutBinding = Binding(
      get: { currentLayout },
      set: { next in
        if let encoded = TalkLayoutCache.shared.encode(next) {
          storedLayout = encoded
        }
      })
    TalkBoard(
      layout: layoutBinding, content: boardContent, showsPanels: columnPreferred, building: building,
      making: newPanel == .asking, panelRise: Size.projectBarRoom - Size.panelRoom, actions: panelActions
    ) {
      IsolatedConversation(
        ref: home.conversation, focusRequest: focusRequest, visit: visit, making: newPanel == .asking,
        fill: fill, bridge: conversationBridge, draftValue: draft, draft: $draft
      )
      .equatable()
    }
    .padding(.top, Size.projectBarRoom)
    .padding(.horizontal, Spacing.m)
    .padding(.bottom, Spacing.s)
    .overlay(alignment: .topTrailing) {
      if boardContent != nil { CornerButtons(layout: layoutBinding, panelsShown: $columnPreferred) }
    }
    .onChange(of: boardContent != nil, initial: true) {
      if boardContent != nil { homeSwitch?.arrived(.panels, in: home) }
    }
    .onChange(of: working) { settle() }
    .acceptingDrops()
    .environment(\.panelHome, home)
    .environment(\.panelReadingsStore, readingsStore)
    .environment(\.panelReadingsHome, home)
    .environment(\.panelMarksStore, marksStore)
    .environment(\.sourceHistoryCache, historyCache)
    .environment(\.pinnedPanels, pinned)
    .environment(\.freshPanels, freshPanels)
    .task(id: home) {
      for await delivered in host.subscribe(WatchPanelColumn(of: home)) {
        if let latest = delivered.value {
          readingsStore.update(with: latest.readings)
          marksStore.update(with: latest.marks)
          let nextContent = PanelBoardContent(slots: latest.slots, refreshing: latest.refreshing)
          if boardContent != nextContent { boardContent = nextContent }
          let nextNames = latest.panelNames
          if panelNames != nextNames {
            if let before = panelNames { freshPanels = nextNames.subtracting(before) }
            panelNames = nextNames
            settle()
          }
        } else {
          if boardContent != nil { boardContent = nil }
          if panelNames != nil {
            panelNames = nil
            settle()
          }
        }
      }
    }
  }

  /// What marks the skeleton of the panel being made, while one is.
  private var building: PanelSources? {
    if case .building(_, _, let sources) = newPanel { sources } else { nil }
  }

  private func settle() {
    newPanel = newPanel?.settled(names: panelNames ?? [], working: working)
  }

  private func syncActions() {
    conversationBridge.update(
      revealPassage: { if let page = Page($0.content) { openPage(page) } },
      attach: attach,
      setMaking: { asking in
        if asking {
          newPanel = .asking
        } else if newPanel == .asking {
          newPanel = nil
        }
      },
      made: { typed in
        newPanel = .building(
          known: panelNames ?? [], started: working,
          sources: PanelSources.named(in: typed, locale: locale))
      },
      working: { working = $0 })
    panelActions.update(
      open: open, openItem: { openPage(.item($0)) },
      ask: ask,
      create: { newPanel = .asking },
      revise: { panel in fill = .revising(panel, serial: (fill?.serial ?? 0) + 1, locale: locale) },
      refresh: { panel in send(RefreshPanel(panel)) },
      moveToTop: { slot in
        let current = TalkLayoutCache.shared.decode(storedLayout)
        let raised = current.raising(slot.key)
        withAnimation(reduceMotion ? nil : Motion.standard) {
          if let encoded = TalkLayoutCache.shared.encode(raised) {
            storedLayout = encoded
          }
        }
        send(MovePanelToTop(slot, in: home))
      },
      remove: { panel in send(RemovePanel(panel)) },
      edit: { command in await sent(command) },
      mark: { command in await sent(command) },
      pin: { panel, pinned in
        guard case .project(let id) = panel.home else { return }
        send(PinPanel(panel.name, of: id, pinned: pinned))
      })
  }

  /// Runs the command and says whether it worked, showing why when it did not.
  private func sent<C: Command>(_ command: C) async -> Bool {
    do throws(HostError) {
      _ = try await host.run(command)
      return true
    } catch {
      failed(error)
      return false
    }
  }

  private func send<C: Command>(_ command: C) {
    Task {
      do throws(HostError) {
        _ = try await host.run(command)
      } catch {
        failed(error)
      }
    }
  }

  /// Says `words` in the home's conversation, as the person.
  private func ask(_ words: String) {
    guard changesAllowed else { return }
    Task {
      do throws(HostError) {
        _ = try await host.run(SendMessage(to: home.conversation, text: words, passage: nil))
      } catch {
        failed(error)
      }
    }
  }

  /// A web page opens over the window; a `loci://` place opens that item.
  private func open(_ url: URL) {
    if let locator = Locator(url.absoluteString), let page = Page(locator.content) {
      openPage(page)
    } else if url.isWebLink {
      peekLink?(url)
    }
  }
}

/// Identity-stable closure bridge for `ConversationScreen` so toggling panels or switching layouts never
/// invalidates `ConversationScreen`'s SwiftUI subtree.
@MainActor
private final class ConversationBridge: Equatable {
  var revealPassage: (Locator) -> Void = { _ in }
  var attach: () -> Void = {}
  var setMaking: (Bool) -> Void = { _ in }
  var made: (String) -> Void = { _ in }
  var working: (Bool) -> Void = { _ in }

  func update(
    revealPassage: @escaping (Locator) -> Void, attach: @escaping () -> Void, setMaking: @escaping (Bool) -> Void,
    made: @escaping (String) -> Void, working: @escaping (Bool) -> Void
  ) {
    self.revealPassage = revealPassage
    self.attach = attach
    self.setMaking = setMaking
    self.made = made
    self.working = working
  }

  nonisolated static func == (lhs: ConversationBridge, rhs: ConversationBridge) -> Bool {
    lhs === rhs
  }
}

/// `Equatable` isolation boundary around `ConversationScreen` so `TalkScreen` / `TalkBoard` panel toggles and
/// layout swaps skip re-evaluating messages and `Composer`.
private struct IsolatedConversation: View, Equatable {
  let ref: ConversationRef
  let focusRequest: Int
  let visit: ConversationVisit
  let making: Bool
  let fill: ComposerFill?
  let bridge: ConversationBridge
  let draftValue: PassageDraft?
  let draft: Binding<PassageDraft?>

  nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
    lhs.ref == rhs.ref && lhs.focusRequest == rhs.focusRequest && lhs.visit === rhs.visit
      && lhs.making == rhs.making && lhs.fill == rhs.fill && lhs.bridge == rhs.bridge
      && lhs.draftValue == rhs.draftValue
  }

  var body: some View {
    ConversationScreen(
      ref: ref, draft: draft,
      revealPassage: { bridge.revealPassage($0) },
      attach: { bridge.attach() },
      focusRequest: focusRequest,
      panelRequest: PanelRequest(
        making: Binding(get: { making }, set: { bridge.setMaking($0) }),
        made: { bridge.made($0) },
        fill: fill,
        working: { bridge.working($0) }),
      visit: visit
    )
  }
}

/// The layout button and the one that shows or hides the panels, in the top right corner of the companion's page.
struct CornerButtons: View {
  @Binding var layout: TalkLayout
  @Binding var panelsShown: Bool

  var body: some View {
    HStack(spacing: Spacing.xxs) {
      LayoutButton(layout: $layout, panelsShown: $panelsShown)
      PanelButton(title: .loci(panelsShown ? "panels.hideColumn" : "panels.showColumn")) {
        panelsShown.toggle()
      }
      .glassEffect(panelsShown ? .identity : .regular, in: .capsule)
    }
    .padding(Spacing.s)
  }
}
