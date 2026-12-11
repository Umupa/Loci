import AppKit
import SwiftUI

/// A rounded-rectangle border stroked with a continuously rotating conic gradient driven directly by Core
/// Animation on the GPU, avoiding per-frame SwiftUI `ViewGraph` and `DisplayLink` ticks while idle.
struct SpinningConicBorder: NSViewRepresentable {
  let cornerRadius: CGFloat
  let lineWidth: CGFloat
  let period: Double
  let colors: [Color]
  let locations: [CGFloat]
  var paused = false

  func sizeThatFits(_ proposal: ProposedViewSize, nsView: SpinningBorderView, context: Context) -> CGSize? {
    proposal.replacingUnspecifiedDimensions()
  }

  func makeNSView(context: Context) -> SpinningBorderView {
    SpinningBorderView(
      cornerRadius: cornerRadius, lineWidth: lineWidth, period: period, colors: colors.map(NSColor.init),
      locations: locations, paused: paused)
  }

  func updateNSView(_ view: SpinningBorderView, context: Context) {
    view.configure(
      cornerRadius: cornerRadius, lineWidth: lineWidth, period: period, colors: colors.map(NSColor.init),
      locations: locations, paused: paused)
  }
}

final class SpinningBorderView: NSView {
  private let gradient = CAGradientLayer()
  private let borderMask = CAShapeLayer()
  private var cornerRadius: CGFloat
  private var lineWidth: CGFloat
  private var period: Double
  private var colors: [NSColor]
  private var locations: [CGFloat]
  private var paused: Bool

  init(
    cornerRadius: CGFloat, lineWidth: CGFloat, period: Double, colors: [NSColor], locations: [CGFloat], paused: Bool
  ) {
    self.cornerRadius = cornerRadius
    self.lineWidth = lineWidth
    self.period = period
    self.colors = colors
    self.locations = locations
    self.paused = paused
    super.init(frame: .zero)
    wantsLayer = true
    gradient.type = .conic
    gradient.startPoint = CGPoint(x: 0.5, y: 0.5)
    gradient.endPoint = CGPoint(x: 1, y: 0.5)
    borderMask.fillColor = nil
    borderMask.strokeColor = NSColor.white.cgColor
    borderMask.lineWidth = lineWidth
    layer?.addSublayer(gradient)
    layer?.mask = borderMask
    applyColors()
    applyPaused()
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { nil }

  override var isFlipped: Bool { true }

  override func hitTest(_ point: NSPoint) -> NSView? { nil }

  func configure(
    cornerRadius: CGFloat, lineWidth: CGFloat, period: Double, colors: [NSColor], locations: [CGFloat], paused: Bool
  ) {
    let geometryChanged = self.cornerRadius != cornerRadius || self.lineWidth != lineWidth
    let colorsChanged = self.colors != colors || self.locations != locations
    let periodChanged = self.period != period
    let pausedChanged = self.paused != paused
    self.cornerRadius = cornerRadius
    self.lineWidth = lineWidth
    self.period = period
    self.colors = colors
    self.locations = locations
    self.paused = paused
    if colorsChanged { applyColors() }
    if geometryChanged { needsLayout = true }
    if periodChanged {
      gradient.removeAnimation(forKey: "spin")
      applyPaused()
    } else if pausedChanged {
      applyPaused()
    }
  }

  override func layout() {
    super.layout()
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    borderMask.frame = bounds
    borderMask.lineWidth = lineWidth
    let inset = lineWidth / 2
    let rect = bounds.insetBy(dx: inset, dy: inset)
    if rect.width > 0, rect.height > 0 {
      let radius = min(cornerRadius, min(rect.width, rect.height) / 2)
      borderMask.path = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
    } else {
      borderMask.path = nil
    }
    let diameter = hypot(bounds.width, bounds.height)
    gradient.bounds = CGRect(x: 0, y: 0, width: diameter, height: diameter)
    gradient.position = CGPoint(x: bounds.midX, y: bounds.midY)
    CATransaction.commit()
    applyPaused()
  }

  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    applyColors()
  }

  override func viewDidMoveToWindow() {
    super.viewDidMoveToWindow()
    if window != nil {
      applyColors()
      applyPaused()
    }
  }

  private func applyPaused() {
    if paused {
      gradient.removeAnimation(forKey: "spin")
    } else {
      ensureAnimation()
    }
  }

  private func applyColors() {
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    effectiveAppearance.performAsCurrentDrawingAppearance {
      gradient.colors = colors.map(\.cgColor)
    }
    gradient.locations = locations.map { NSNumber(value: Double($0)) }
    CATransaction.commit()
  }

  private func ensureAnimation() {
    guard gradient.animation(forKey: "spin") == nil, period > 0 else { return }
    let spin = CABasicAnimation(keyPath: "transform.rotation.z")
    spin.fromValue = 0.0
    spin.toValue = Double.pi * 2
    spin.duration = period
    spin.repeatCount = .infinity
    spin.isRemovedOnCompletion = false
    gradient.add(spin, forKey: "spin")
  }
}
