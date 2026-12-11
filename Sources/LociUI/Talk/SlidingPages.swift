import LociModel
import SwiftUI

/// The companion's pages side by side in the project bar's order: turning to another slides it in from its
/// side as the one in front slides out, and two fingers across the trackpad drag the pages beside it into view.
/// Each kept page lives in its own isolated AppKit hosting view so turning between homes or swiping moves only
/// two GPU layers without diffing or laying out untouched pages.
struct SlidingPages<Content: View, Key: Equatable>: View {
  let front: SlidePage
  let order: [Home]
  /// The projects whose pages stay made while others show.
  let kept: [Project.ID]
  /// Whether a new project's page is made, in front or on its way out.
  let newProject: Bool
  /// A project just made from a new project's page, which takes that page's place without sliding.
  let handed: Project.ID?
  /// Changes when the page in front is put there at once, as when the window opens.
  let jump: Int
  /// Whether a swipe may turn pages now.
  let swipes: Bool
  let travel: PageTravel
  /// Opens the home a swipe turned to; its page is already made.
  let open: (Home) -> Void
  /// A drag or turn has left the resting front page, so focus must be restored when the strip settles.
  var onLeave: () -> Void = {}
  /// The slide to this page is over and only it is on screen.
  let settled: (SlidePage) -> Void
  let contentKey: (SlidePage) -> Key
  var now: () -> ContinuousClock.Instant = { .now }
  @ViewBuilder let content: (SlidePage) -> Content
  @Environment(\.reducesMotion) private var reduceMotion
  /// Non-observed slide and strip state so warm clicks and swipes never trigger redundant `SlidingPages` passes.
  @State private var turning = Turning()
  @State private var activities = PageActivityRegistry()
  @State private var deck = PageDeckController()
  /// Passing projects temporarily mounted during a swipe past the kept set.
  @State private var passing: [Project.ID] = []
  @State private var width: CGFloat = 0

  var body: some View {
    PageDeckStage(
      pages: pages, controller: deck, activities: activities, travel: travel, contentKey: contentKey,
      onMade: appeared, content: content
    )
    .background { PageSwipe(enabled: swipes && !newProject, actions: swipe) }
    .onGeometryChange(for: CGFloat.self) {
      $0.size.width
    } action: {
      width = $0
    }
    .onChange(of: front) { turn(to: front) }
    .onChange(of: jump, initial: true) {
      turning.cancelSettle()
      turning.arriving = nil
      turning.flight = nil
      turning.swiping = false
      turning.strip = PageStrip(front: front)
      travel.position = 0
      travel.pull = 0
      travel.heading = front
      syncPassing()
      syncActivities()
      deck.applyImmediate(front: turning.strip.front, slots: turning.strip.slotMap, position: 0)
    }
    .onChange(of: kept) {
      syncPassing()
      syncActivities()
    }
    .onDisappear { turning.cancelSettle() }
  }

  /// The chat's page, the kept projects' and any passing swiped project in stable order, then a new project's.
  private var pages: [SlidePage] {
    let projectIDs = Set(kept).union(passing)
    let orderedProjects = projectIDs.sorted().map { SlidePage.home(.project($0)) }
    return [.home(.chat)] + orderedProjects + (newProject ? [.newProject] : [])
  }

  /// Where the strip is shown now, partway through a slide or not.
  private var shown: Double { turning.flight?.position(at: now()) ?? travel.position }

  private func turn(to page: SlidePage) {
    turning.arriving = nil
    let speed = turning.release ?? 0
    turning.release = nil
    if case .home(.project(let id)) = page, turning.strip.front == .newProject, id == handed {
      turning.strip.hand(to: page)
      travel.heading = page
      finish()
      return
    }
    guard let side = HomeSlide.side(from: turning.strip.front, to: page, in: order) else { return }
    if reduceMotion {
      turning.strip.turn(to: page, on: side, from: travel.position)
      travel.heading = page
      finish()
    } else if travel.made.contains(page) {
      turning.strip.turn(to: page, on: side, from: shown)
      slide(speed: speed)
    } else {
      turning.strip.bring(page, on: side, from: shown)
      turning.arriving = (page, side)
      syncPassing()
      syncActivities()
      deck.applyImmediate(
        front: turning.strip.front, slots: turning.strip.slotMap, position: shown, resignOffscreen: false)
    }
  }

  private func appeared(_ page: SlidePage) {
    travel.made.insert(page)
    guard let arriving = turning.arriving, arriving.page == page else { return }
    turning.arriving = nil
    guard turning.strip.front != page else { return }
    turning.strip.turn(to: page, on: arriving.side, from: shown)
    slide(speed: 0)
  }

  /// Slides the strip to the page in front from where it is shown, setting off at `speed` pages a second; Core
  /// Animation drives the two page layers on the GPU while the bar's slider lets go of the fingers' pull.
  private func slide(speed: Double) {
    turning.cancelSettle()
    turning.serial += 1
    let mine = turning.serial
    let flight = PageFlight(from: shown, to: turning.strip.frontPosition, speed: speed, start: now())
    turning.flight = flight
    turning.swiping = false
    travel.position = flight.to
    syncPassing()
    syncActivities()
    if travel.heading != turning.strip.front { travel.heading = turning.strip.front }
    if travel.pull != 0 {
      withAnimation(flight.animation) { travel.pull = 0 }
    }
    let duration = deck.animateSlide(front: turning.strip.front, slots: turning.strip.slotMap, flight: flight)
    turning.settleTask = Task {
      try? await Task.sleep(for: .seconds(duration))
      guard !Task.isCancelled, turning.serial == mine else { return }
      finish()
    }
  }

  private func finish() {
    turning.cancelSettle()
    turning.flight = nil
    turning.swiping = false
    turning.strip.settle()
    travel.position = 0
    if travel.pull != 0 { travel.pull = 0 }
    syncPassing()
    syncActivities()
    deck.applyImmediate(front: turning.strip.front, slots: turning.strip.slotMap, position: 0)
    settled(turning.strip.front)
  }

  private func syncPassing() {
    let keptSet = Set(kept)
    let next = turning.strip.onScreen.compactMap { page -> Project.ID? in
      guard case .home(.project(let id)) = page, !keptSet.contains(id) else { return nil }
      return id
    }.sorted()
    if passing != next { passing = next }
  }

  private func syncActivities() {
    activities.update(
      front: turning.strip.front, onScreen: Set(turning.strip.onScreen), sliding: turning.isSliding, kept: Set(pages))
  }

  private var swipe: PageSwipeActions {
    PageSwipeActions(
      began: {
        guard case .home(let home) = turning.strip.front else { return }
        turning.cancelSettle()
        turning.serial += 1
        turning.release = nil
        let from = shown
        turning.flight = nil
        turning.swiping = true
        travel.position = from
        turning.drawn = CGFloat(turning.strip.frontPosition - from) * width
        turning.strip.peek(
          left: HomeSlide.neighbour(of: home, on: .left, in: order).map(SlidePage.home),
          right: HomeSlide.neighbour(of: home, on: .right, in: order).map(SlidePage.home), from: from)
        onLeave()
        syncPassing()
        syncActivities()
        deck.applyImmediate(
          front: turning.strip.front, slots: turning.strip.slotMap, position: from, resignOffscreen: false)
      },
      moved: { offset in
        guard case .home(let home) = turning.strip.front, !reduceMotion, width > 0 else { return }
        let total = turning.drawn + offset
        let toward: Side = total < 0 ? .right : .left
        let end = HomeSlide.neighbour(of: home, on: toward, in: order) == nil
        let drawn = end ? HomeSlide.resisted(total, width: width) : total
        let pos = turning.strip.position(dragged: drawn, width: width)
        travel.position = pos
        deck.applyImmediate(
          front: turning.strip.front, slots: turning.strip.slotMap, position: pos, resignOffscreen: false)
        let nextPull = end ? 0 : max(-1, min(1, -Double(drawn / width)))
        if travel.pull != nextPull { travel.pull = nextPull }
      },
      ended: { offset, velocity in
        let total = turning.drawn + offset
        turning.drawn = 0
        turning.swiping = false
        let speed = width > 0 ? -Double((velocity ?? 0) / width) : 0
        if case .home(let home) = turning.strip.front, let velocity,
          let side = HomeSlide.outcome(offset: total, velocity: velocity, width: width),
          let next = HomeSlide.neighbour(of: home, on: side, in: order)
        {
          turning.release = speed
          open(next)
        } else if reduceMotion {
          finish()
        } else {
          slide(speed: speed)
        }
      })
  }
}

/// Where the companion's pages are as they slide, apart from the pages themselves, so a slide or a drag moves
/// them without making any page again; the project bar follows it too.
@MainActor
@Observable
final class PageTravel {
  /// Where the strip of pages is, in pages from its start; driven directly on `PageDeckView` layers.
  @ObservationIgnored var position: Double = 0
  /// How far two fingers have drawn the page in front toward the one beside it, in pages; toward the right one
  /// above zero.
  var pull: Double = 0
  /// The page in front, or the one the pages are sliding to.
  var heading: SlidePage = .home(.chat)
  /// The pages made so far.
  @ObservationIgnored var made: Set<SlidePage> = []

  /// Shows the pages going to `page` as soon as it is chosen, when its page is made and so slides at once. A page
  /// still to be made is shown as where they are going once it starts to slide in. Changing it with the choice,
  /// before the slide starts, keeps the bar's change out of the slide's first frame, which would cost it dearly.
  func head(to page: SlidePage) {
    if made.contains(page), heading != page { heading = page }
  }
}

/// Slide bookkeeping kept off `@State` so warm clicks, swipes, and slide settlements never force extra SwiftUI
/// re-evaluations of `SlidingPages`.
@MainActor
private final class Turning {
  var strip = PageStrip(front: .home(.chat))
  var arriving: (page: SlidePage, side: Side)?
  var flight: PageFlight?
  var swiping = false
  var drawn: CGFloat = 0
  var release: Double?
  var serial = 0
  var settleTask: Task<Void, Never>?

  var isSliding: Bool { flight != nil || swiping }

  func cancelSettle() {
    settleTask?.cancel()
    settleTask = nil
  }
}
