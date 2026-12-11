import LociModel
import SwiftUI

/// Key identifying a next-up card's frame within the specific home whose deck drew it.
struct CardAnchorKey: Hashable {
  let home: Home
  let card: EntityID
}

/// Non-observed store of card and seal frames in `CompanionPage.space`, read only when a card or new-project
/// seal actually flies so bar animations never invalidate `CompanionPage` via `PreferenceKey`.
@MainActor
final class FlightAnchors {
  var cards: [CardAnchorKey: CGRect] = [:]
  var seals: [Home: CGRect] = [:]
  var newSeal: CGRect?
  var barOrigin = CGPoint.zero

  func cardFrame(_ card: EntityID, in home: Home) -> CGRect? {
    cards[CardAnchorKey(home: home, card: card)]
  }

  func sealFrame(for home: Home) -> CGRect? {
    seals[home]?.offsetBy(dx: barOrigin.x, dy: barOrigin.y)
  }

  var newSealFrame: CGRect? {
    newSeal?.offsetBy(dx: barOrigin.x, dy: barOrigin.y)
  }
}

extension EnvironmentValues {
  /// Non-observed frame store for card and seal flights inside `CompanionPage`.
  @Entry var flightAnchors: FlightAnchors?
}

/// A started card on its way: it rises, shrinks and falls into its seal, then is gone.
struct CardFlight: View {
  let card: NextUp
  let project: Project?
  let from: CGRect
  let to: CGRect
  let landed: () -> Void
  @State private var stage = Stage.deck

  enum Stage { case deck, rising, seal }

  var body: some View {
    NextUpFace {
      VStack(alignment: .leading, spacing: 4) {
        NextUpSource(project: project)
        Text(verbatim: card.what).font(.system(size: 14)).foregroundStyle(Palette.ink).lineLimit(2)
      }
      .padding(EdgeInsets(top: 14, leading: 18, bottom: 14, trailing: 14))
    }
    .frame(width: from.width, height: from.height)
    .scaleEffect(scale)
    .opacity(stage == .seal ? 0 : 1)
    .position(place)
    .allowsHitTesting(false)
    .onAppear(perform: fly)
  }

  private var scale: CGFloat {
    switch stage {
    case .deck: 1
    case .rising: 0.55
    case .seal: 0.12
    }
  }

  private var place: CGPoint {
    let start = CGPoint(x: from.midX, y: from.midY)
    let end = CGPoint(x: to.midX, y: to.midY)
    switch stage {
    case .deck: return start
    case .rising: return CGPoint(x: (start.x + end.x) / 2, y: (start.y + end.y) / 2 - 60)
    case .seal: return end
    }
  }

  private func fly() {
    withAnimation(.timingCurve(0.5, 0, 0.3, 1, duration: 0.36)) {
      stage = .rising
    } completion: {
      withAnimation(.timingCurve(0.5, 0, 0.3, 1, duration: 0.36)) {
        stage = .seal
      } completion: {
        landed()
      }
    }
  }
}

extension View {
  /// Records where the seal of `home` sits in `CompanionPage.space`.
  func sealAnchor(_ home: Home?) -> some View {
    modifier(SealAnchorReporter(home: home))
  }

  /// Records where the blank seal of a new project sits in `CompanionPage.space`.
  func newSealAnchor() -> some View {
    modifier(NewSealAnchorReporter())
  }

  /// Records where a next-up card sits in `CompanionPage.space` while its page is in front.
  func cardAnchor(_ card: EntityID) -> some View {
    modifier(CardAnchorReporter(card: card))
  }
}

private struct SealAnchorReporter: ViewModifier {
  let home: Home?
  @Environment(\.flightAnchors) private var anchors

  func body(content: Content) -> some View {
    content.onGeometryChange(for: CGRect.self) {
      $0.frame(in: .named(CompanionPage.space))
    } action: { frame in
      if let home { anchors?.seals[home] = frame }
    }
  }
}

private struct NewSealAnchorReporter: ViewModifier {
  @Environment(\.flightAnchors) private var anchors

  func body(content: Content) -> some View {
    content
      .onGeometryChange(for: CGRect.self) {
        $0.frame(in: .named(CompanionPage.space))
      } action: { frame in
        anchors?.newSeal = frame
      }
      .onDisappear { anchors?.newSeal = nil }
  }
}

private struct CardAnchorReporter: ViewModifier {
  let card: EntityID
  @Environment(\.flightAnchors) private var anchors
  @Environment(\.panelHome) private var home

  func body(content: Content) -> some View {
    content.onGeometryChange(for: CGRect.self) {
      $0.frame(in: .named(CompanionPage.space))
    } action: { frame in
      if !frame.isEmpty { anchors?.cards[CardAnchorKey(home: home, card: card)] = frame }
    }
  }
}

/// A new project's large seal on its way into the bar: it shrinks along an arc into the blank seal waiting
/// there, then is gone.
struct SealFlight: View {
  let symbol: String?
  let from: CGRect
  let to: CGRect
  let landed: () -> Void
  @State private var progress = 0.0

  var body: some View {
    HeroSeal(symbol: symbol)
      .modifier(Arc(progress: progress, from: from, to: to))
      .allowsHitTesting(false)
      .onAppear {
        withAnimation(Motion.sealFlight) {
          progress = 1
        } completion: {
          landed()
        }
      }
  }

  /// Along a curve that bows up and out, shrinking from the large seal to the bar's.
  private struct Arc: ViewModifier, Animatable {
    var progress: Double
    let from: CGRect
    let to: CGRect

    nonisolated var animatableData: Double {
      get { progress }
      set { progress = newValue }
    }

    func body(content: Content) -> some View {
      let start = CGPoint(x: from.midX, y: from.midY)
      let end = CGPoint(x: to.midX, y: to.midY)
      let bend = CGPoint(x: start.x + (end.x - start.x) * 0.2, y: min(start.y, end.y) - 40)
      let t = progress
      let point = CGPoint(
        x: (1 - t) * (1 - t) * start.x + 2 * (1 - t) * t * bend.x + t * t * end.x,
        y: (1 - t) * (1 - t) * start.y + 2 * (1 - t) * t * bend.y + t * t * end.y)
      let scale = 1 + (to.width / max(from.width, 1) - 1) * t
      content
        .scaleEffect(scale)
        .opacity(t > 0.96 ? 0 : 1)
        .position(point)
    }
  }
}
