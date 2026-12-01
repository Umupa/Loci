import LociGlance
import LociModel
import SwiftUI

/// The deck of next-up cards at the top of a page: the newest in front, the rest peeking out beneath it. A
/// sideways swipe sends the front card to the back.
struct NextUpDeck: View {
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  let cards: [NextUp]
  let projects: ProjectBar?
  @State private var order = DeckOrder(count: 0)
  @State private var drag: CGFloat = 0

  static let cardHeight: CGFloat = 132
  /// How many cards show behind the front one.
  static let peeking = 2

  var body: some View {
    ZStack(alignment: .top) {
      ForEach(Array(cards.enumerated()), id: \.element.id) { index, card in
        let depth = order.depth(of: index)
        if depth <= Self.peeking {
          NextUpCard(card: card, project: project(of: card))
            .scaleEffect(1 - CGFloat(depth) * 0.05, anchor: .bottom)
            .offset(x: depth == 0 ? drag : 0, y: CGFloat(depth) * 9)
            .opacity(depth == 0 ? 1 : 1 - Double(depth) * 0.25)
            .zIndex(Double(cards.count - depth))
            .allowsHitTesting(depth == 0)
            .accessibilityHidden(depth != 0)
        }
      }
    }
    .frame(height: Self.cardHeight + CGFloat(min(cards.count - 1, Self.peeking)) * 9, alignment: .top)
    .padding(.bottom, 6)
    .gesture(swipe)
    .onChange(of: cards.map(\.id), initial: true) { order = DeckOrder(count: cards.count) }
    .sensoryFeedback(.selection, trigger: order.front)
  }

  private var swipe: some Gesture {
    DragGesture(minimumDistance: 12)
      .onChanged { value in
        guard abs(value.translation.width) > abs(value.translation.height) else { return }
        drag = value.translation.width
      }
      .onEnded { value in
        withAnimation(Motion.spring(reduced: reduceMotion)) {
          if value.translation.width < -60 {
            order.next()
          } else if value.translation.width > 60 {
            order.previous()
          }
          drag = 0
        }
      }
  }

  private func project(of card: NextUp) -> Project? {
    guard let id = card.home.project else { return nil }
    return projects?.projects.first { $0.id == id }
  }
}

/// One next-up card: where it is from, when it came, what happened, and the button that starts it.
struct NextUpCard: View {
  @Environment(MobileShell.self) private var shell
  @Environment(\.host) private var host
  @Environment(\.mac) private var mac
  let card: NextUp
  let project: Project?

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack(spacing: 8) {
        Stamp(project)
        Text(project?.name.map { LocalizedStringResource(stringLiteral: $0) } ?? .mobile("tab.chat"))
          .font(.system(size: 13)).foregroundStyle(Ink.inkMuted)
        Spacer(minLength: 0)
        Text(verbatim: Self.time(card.shownAt.date)).font(Typeface.monoSmall).foregroundStyle(Ink.inkFaint)
      }
      .frame(height: 22)
      Text(verbatim: card.what)
        .font(.system(size: 16)).foregroundStyle(Ink.ink)
        .lineSpacing(3)
        .lineLimit(3)
        .padding(.trailing, startable ? 58 : 0)
      Spacer(minLength: 0)
    }
    .padding(.horizontal, 18)
    .padding(.vertical, 15)
    .frame(maxWidth: .infinity, alignment: .leading)
    .frame(height: NextUpDeck.cardHeight)
    .cardFace(corner: Metrics.cardCorner)
    .overlay(alignment: .bottomTrailing) {
      if startable {
        Button(action: start) {
          Image(systemName: "arrow.right").font(.system(size: 18, weight: .bold)).foregroundStyle(Ink.onAccent)
            .frame(width: 44, height: 44)
            .background(Ink.accent, in: .circle)
            .shadow(color: Ink.accent.dark.opacity(0.5), radius: 8, y: 6)
        }
        .buttonStyle(.plain)
        .padding(14)
        .disabled(mac?.isOffline == true)
        .pointerLift()
        .accessibilityLabel(Text(.mobile("nextUp.start")))
      }
    }
    .contentShape(.rect(cornerRadius: Metrics.cardCorner, style: .continuous))
    .contextMenu {
      if mac?.isOffline != true { DeckMenu(card: card, choose: choose) }
    }
  }

  private func choose(_ choice: DeckChoice) {
    guard let sent = choice.choice(for: card) else { return }
    Task {
      guard let after = try? await host.run(SetNextUp(card.id, sent, version: card.version)) else { return }
      switch sent {
      case .later: shell.deckNotice = DeckNotice(card: after, later: true)
      case .decline: shell.deckNotice = DeckNotice(card: after, later: false)
      case .keep, .restore: break
      }
    }
  }

  /// A card that asks a question can be started from the phone; an approval waits for the Mac.
  private var startable: Bool {
    if case .ask = card.kind { true } else { false }
  }

  private func start() {
    Task {
      guard (try? await host.run(StartNextUp(card.id, version: card.version))) != nil else { return }
      if let project {
        shell.project = project
        shell.projectSegment = .talk
      } else {
        shell.tab = .chat
      }
    }
  }

  /// `09:15` today, the weekday within a week, the date before that.
  static func time(_ date: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
    if calendar.isDate(date, inSameDayAs: now) {
      return date.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits))
    }
    if let days = calendar.dateComponents([.day], from: date, to: now).day, days < 7 {
      return date.formatted(.dateTime.weekday(.abbreviated))
    }
    return date.formatted(.dateTime.month(.defaultDigits).day())
  }
}
