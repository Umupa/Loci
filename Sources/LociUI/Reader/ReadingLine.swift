import AppKit
import SwiftUI

/// How far down the text the reader has scrolled, told to the line along its top. It does not go through SwiftUI,
/// which would lay the whole window out again on every frame of a scroll.
@MainActor
final class ScrollProgressBox {
  private(set) var share = 0.0
  fileprivate weak var line: ReadingLineView?

  func update(_ next: Double) {
    let clamped = min(max(next, 0), 1)
    guard clamped == 0 || clamped == 1 || abs(clamped - share) >= 0.002 else { return }
    share = clamped
    line?.show(clamped)
  }
}

/// A thin amber line along the top of the text, as long as the share of it read, cut to the page's rounded corners.
struct ReadingLine: NSViewRepresentable {
  let progress: ScrollProgressBox
  /// Shown instead of where the reader is, for a snapshot.
  var fixed: Double?
  /// Its trailing end meets the page's corner, rather than a panel beside the text.
  var roundsTrailing = true

  func makeNSView(context: Context) -> ReadingLineView { ReadingLineView() }

  func updateNSView(_ view: ReadingLineView, context: Context) {
    progress.line = view
    view.roundsTrailing = roundsTrailing
    view.show(fixed ?? progress.share)
  }

  func sizeThatFits(_ proposal: ProposedViewSize, nsView: ReadingLineView, context: Context) -> CGSize? {
    CGSize(width: proposal.width ?? 0, height: 2)
  }
}

extension View {
  /// The reading line along the top, while `shown`.
  func readingLine(_ progress: ScrollProgressBox, fixed: Double?, shown: Bool, roundsTrailing: Bool) -> some View {
    overlay(alignment: .top) {
      if shown { ReadingLine(progress: progress, fixed: fixed, roundsTrailing: roundsTrailing) }
    }
  }
}

final class ReadingLineView: NSView {
  private let amber = CALayer()
  private let corners = CAShapeLayer()
  private var share = 0.0
  var roundsTrailing = true {
    didSet { if roundsTrailing != oldValue { needsLayout = true } }
  }

  init() {
    super.init(frame: .zero)
    wantsLayer = true
    amber.anchorPoint = .zero
    layer?.addSublayer(amber)
    layer?.mask = corners
  }

  required init?(coder: NSCoder) { nil }

  override func hitTest(_ point: NSPoint) -> NSView? { nil }

  override func layout() {
    super.layout()
    corners.frame = bounds
    corners.path = Self.cardTop(of: bounds, roundsTrailing: roundsTrailing)
    show(share)
  }

  /// The top of the page's card over `bounds`, which lie along its top edge: what of the line shows inside it.
  static func cardTop(of bounds: CGRect, roundsTrailing: Bool) -> CGPath {
    let radius = Radius.page
    let card = CGRect(
      x: bounds.minX, y: bounds.maxY - radius * 2, width: bounds.width + (roundsTrailing ? 0 : radius * 2),
      height: radius * 2)
    return CGPath(roundedRect: card, cornerWidth: radius, cornerHeight: radius, transform: nil)
  }

  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    show(share)
  }

  func show(_ share: Double) {
    self.share = min(max(share, 0), 1)
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    effectiveAppearance.performAsCurrentDrawingAppearance { amber.backgroundColor = Tones.Active.fill.cgColor }
    amber.bounds = CGRect(x: 0, y: 0, width: bounds.width * self.share, height: bounds.height)
    CATransaction.commit()
  }
}
