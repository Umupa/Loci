import LociGlance
import LociModel
import SwiftUI

/// What the person can do with a next-up card besides starting it, the same as on the Mac: keep it where it
/// is, put it off, or decline it.
enum DeckChoice: CaseIterable {
  case keep
  case inAnHour
  case tonight
  case tomorrow
  case decline

  /// The choice sent for the card; keeping a card already kept puts it back as new.
  func choice(for card: NextUp) -> SetNextUp.Choice? {
    switch self {
    case .keep: return card.place == .kept ? .restore : .keep
    case .inAnHour: return .later(.after(minutes: 60))
    case .tonight: return TimeOfDay(hour: 20, minute: 0).map { .later(.next($0)) }
    case .tomorrow: return TimeOfDay(hour: 9, minute: 0).map { .later(.next($0)) }
    case .decline: return .decline
    }
  }
}

/// The card's menu: 留着, 稍后 with its three times, 不要.
struct DeckMenu: View {
  let card: NextUp
  let choose: (DeckChoice) -> Void

  var body: some View {
    Button(card.place == .kept ? .mobile("deck.unkeep") : .mobile("deck.keep"), systemImage: "pin") {
      choose(.keep)
    }
    Menu(.mobile("deck.later"), systemImage: "clock") {
      Button(.mobile("deck.inAnHour")) { choose(.inAnHour) }
      Button(.mobile("deck.tonight")) { choose(.tonight) }
      Button(.mobile("deck.tomorrow")) { choose(.tomorrow) }
    }
    Button(.mobile("deck.decline"), systemImage: "xmark", role: .destructive) { choose(.decline) }
  }
}

/// A glass line over the composer after a card was put off or declined, to take it back.
struct DeckNoticeBar: View {
  @Environment(MobileShell.self) private var shell
  @Environment(\.host) private var host
  let notice: DeckNotice

  /// How long the line stays.
  static let shown = Duration.seconds(4)

  var body: some View {
    HStack(spacing: 14) {
      Text(notice.later ? .mobile("deck.putOff") : .mobile("deck.declined"))
        .font(.system(size: 15)).foregroundStyle(Ink.ink)
      Button(.mobile("deck.undo")) {
        shell.deckNotice = nil
        Task { _ = try? await host.run(SetNextUp(notice.card.id, .restore, version: notice.card.version)) }
      }
      .font(.system(size: 15, weight: .semibold))
      .foregroundStyle(Ink.accentInk)
      .buttonStyle(.plain)
    }
    .padding(.horizontal, 18)
    .frame(height: 44)
    .background(Ink.paperVeil, in: .capsule)
    .lociGlass(in: .capsule)
    .task(id: notice) {
      try? await Task.sleep(for: Self.shown)
      if shell.deckNotice == notice { shell.deckNotice = nil }
    }
  }
}
