import AppKit
import SwiftUI

/// GPU-composited concentric ring chart whose initial sweep runs in Core Animation via `CAShapeLayer.strokeEnd`,
/// avoiding per-frame SwiftUI `ViewGraph` ticks during page opens.
struct PanelGrowRing: NSViewRepresentable {
  let shares: [Double]
  let lineWidth: CGFloat
  let inset: CGFloat
  let colors: [Color]
  let reduceMotion: Bool

  func makeNSView(context: Context) -> RingLayerView {
    RingLayerView(
      shares: shares, lineWidth: lineWidth, inset: inset, colors: colors.map(NSColor.init),
      reduceMotion: reduceMotion)
  }

  func updateNSView(_ view: RingLayerView, context: Context) {
    view.configure(
      shares: shares, lineWidth: lineWidth, inset: inset, colors: colors.map(NSColor.init),
      reduceMotion: reduceMotion)
  }

  func sizeThatFits(_ proposal: ProposedViewSize, nsView: RingLayerView, context: Context) -> CGSize? {
    proposal.replacingUnspecifiedDimensions()
  }
}

final class RingLayerView: NSView {
  private static let noActions: [String: any CAAction] = [
    "path": NSNull(), "strokeStart": NSNull(), "strokeEnd": NSNull(), "strokeColor": NSNull(),
    "lineWidth": NSNull(), "bounds": NSNull(), "position": NSNull(),
  ]
  private static let gap = 0.012
  private var shares: [Double]
  private var lineWidth: CGFloat
  private var inset: CGFloat
  private var colors: [NSColor]
  private var reduceMotion: Bool
  private var segments: [CAShapeLayer] = []
  private var hasAnimated = false

  init(shares: [Double], lineWidth: CGFloat, inset: CGFloat, colors: [NSColor], reduceMotion: Bool) {
    self.shares = shares
    self.lineWidth = lineWidth
    self.inset = inset
    self.colors = colors
    self.reduceMotion = reduceMotion
    super.init(frame: .zero)
    wantsLayer = true
    rebuildSegments()
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { nil }

  override var isFlipped: Bool { true }
  override func hitTest(_ point: NSPoint) -> NSView? { nil }

  func configure(shares: [Double], lineWidth: CGFloat, inset: CGFloat, colors: [NSColor], reduceMotion: Bool) {
    let changed =
      self.shares != shares || self.lineWidth != lineWidth || self.inset != inset
      || self.colors.count != colors.count
    self.shares = shares
    self.lineWidth = lineWidth
    self.inset = inset
    self.colors = colors
    self.reduceMotion = reduceMotion
    if segments.count != shares.count {
      rebuildSegments()
    }
    if changed {
      needsLayout = true
    }
    applyColors()
  }

  override func layout() {
    super.layout()
    guard bounds.width > 0, bounds.height > 0, !segments.isEmpty else { return }
    let radius = min(bounds.width, bounds.height) / 2 - (inset + lineWidth / 2)
    guard radius > 0 else { return }
    let path = CGMutablePath()
    path.addArc(
      center: CGPoint(x: bounds.midX, y: bounds.midY), radius: radius,
      startAngle: -.pi / 2, endAngle: 3 * .pi / 2, clockwise: false)
    let total = max(shares.reduce(0, +), 1)
    let shouldAnimate = !hasAnimated && !reduceMotion
    if shouldAnimate { hasAnimated = true }
    var running = 0.0
    for (index, share) in shares.enumerated() {
      let start = running / total
      running += share
      let end = start + max(share / total - Self.gap, 0)
      let segment = segments[index]
      segment.frame = bounds
      segment.lineWidth = lineWidth
      segment.path = path
      segment.strokeStart = start
      segment.strokeEnd = end
      if shouldAnimate {
        let sweep = CABasicAnimation(keyPath: "strokeEnd")
        sweep.fromValue = start
        sweep.toValue = end
        sweep.duration = 1.1
        sweep.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.3, 1)
        segment.add(sweep, forKey: "grow")
      }
    }
    applyColors()
  }

  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    applyColors()
  }

  private func rebuildSegments() {
    for segment in segments { segment.removeFromSuperlayer() }
    segments = shares.indices.map { _ in
      let shape = CAShapeLayer()
      shape.fillColor = nil
      shape.lineCap = .butt
      shape.lineWidth = lineWidth
      shape.actions = Self.noActions
      layer?.addSublayer(shape)
      return shape
    }
    needsLayout = true
  }

  private func applyColors() {
    guard !colors.isEmpty else { return }
    effectiveAppearance.performAsCurrentDrawingAppearance {
      for (index, segment) in segments.enumerated() {
        segment.strokeColor = colors[index % colors.count].cgColor
      }
    }
  }
}

/// GPU-composited sliding marker circle for `PanelRulerView` and `PanelZonesView` driven by `CABasicAnimation`.
struct PanelGrowThumb: NSViewRepresentable {
  let share: Double?
  let diameter: CGFloat
  let borderWidth: CGFloat
  let borderColor: Color
  let shadowRadius: CGFloat
  let reduceMotion: Bool

  func makeNSView(context: Context) -> ThumbLayerView {
    ThumbLayerView(
      share: share, diameter: diameter, borderWidth: borderWidth, borderColor: NSColor(borderColor),
      shadowRadius: shadowRadius, reduceMotion: reduceMotion)
  }

  func updateNSView(_ view: ThumbLayerView, context: Context) {
    view.configure(
      share: share, diameter: diameter, borderWidth: borderWidth, borderColor: NSColor(borderColor),
      shadowRadius: shadowRadius, reduceMotion: reduceMotion)
  }

  func sizeThatFits(_ proposal: ProposedViewSize, nsView: ThumbLayerView, context: Context) -> CGSize? {
    proposal.replacingUnspecifiedDimensions()
  }
}

final class ThumbLayerView: NSView {
  private static let noActions: [String: any CAAction] = [
    "position": NSNull(), "bounds": NSNull(), "hidden": NSNull(),
    "backgroundColor": NSNull(), "borderColor": NSNull(),
  ]
  private let thumb = CALayer()
  private var share: Double?
  private var diameter: CGFloat
  private var borderWidth: CGFloat
  private var borderColor: NSColor
  private var shadowRadius: CGFloat
  private var reduceMotion: Bool
  private var hasAnimated = false
  private var lastX: CGFloat?

  init(
    share: Double?, diameter: CGFloat, borderWidth: CGFloat, borderColor: NSColor,
    shadowRadius: CGFloat, reduceMotion: Bool
  ) {
    self.share = share
    self.diameter = diameter
    self.borderWidth = borderWidth
    self.borderColor = borderColor
    self.shadowRadius = shadowRadius
    self.reduceMotion = reduceMotion
    super.init(frame: .zero)
    wantsLayer = true
    layer?.masksToBounds = false
    thumb.bounds = CGRect(x: 0, y: 0, width: diameter, height: diameter)
    thumb.cornerRadius = diameter / 2
    thumb.borderWidth = borderWidth
    thumb.shadowOpacity = 0.2
    thumb.shadowRadius = shadowRadius
    thumb.shadowOffset = CGSize(width: 0, height: 1)
    thumb.actions = Self.noActions
    layer?.addSublayer(thumb)
    applyColors()
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { nil }

  override var isFlipped: Bool { true }
  override func hitTest(_ point: NSPoint) -> NSView? { nil }

  func configure(
    share: Double?, diameter: CGFloat, borderWidth: CGFloat, borderColor: NSColor,
    shadowRadius: CGFloat, reduceMotion: Bool
  ) {
    let geometryChanged = self.share != share || self.diameter != diameter || self.borderWidth != borderWidth
    self.share = share
    self.diameter = diameter
    self.borderWidth = borderWidth
    self.borderColor = borderColor
    self.shadowRadius = shadowRadius
    self.reduceMotion = reduceMotion
    if geometryChanged {
      thumb.bounds = CGRect(x: 0, y: 0, width: diameter, height: diameter)
      thumb.cornerRadius = diameter / 2
      thumb.borderWidth = borderWidth
      needsLayout = true
    }
    applyColors()
  }

  override func layout() {
    super.layout()
    guard let share, bounds.width > 0 else {
      thumb.isHidden = true
      return
    }
    let targetX = bounds.width * CGFloat(min(max(share, 0), 1))
    let targetY = bounds.midY
    thumb.isHidden = false
    thumb.position = CGPoint(x: targetX, y: targetY)
    if !hasAnimated {
      hasAnimated = true
      if !reduceMotion {
        let slide = CABasicAnimation(keyPath: "position.x")
        slide.fromValue = CGFloat(0)
        slide.toValue = targetX
        slide.duration = 1.1
        slide.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.3, 1)
        thumb.add(slide, forKey: "slide")
      }
    } else if !reduceMotion, let previous = lastX, abs(previous - targetX) > 0.5 {
      let slide = CABasicAnimation(keyPath: "position.x")
      slide.fromValue = previous
      slide.toValue = targetX
      slide.duration = 0.25
      slide.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
      thumb.add(slide, forKey: "slide")
    }
    lastX = targetX
  }

  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    applyColors()
  }

  private func applyColors() {
    effectiveAppearance.performAsCurrentDrawingAppearance {
      thumb.backgroundColor = Tones.surface.cgColor
      thumb.borderColor = borderColor.cgColor
      thumb.shadowColor = NSColor.black.cgColor
    }
  }
}

/// GPU-composited capsule progress bar whose initial left-to-right growth runs in Core Animation.
struct PanelGrowBar: NSViewRepresentable {
  let fraction: Double
  let reduceMotion: Bool

  func makeNSView(context: Context) -> BarLayerView {
    BarLayerView(fraction: fraction, reduceMotion: reduceMotion)
  }

  func updateNSView(_ view: BarLayerView, context: Context) {
    view.configure(fraction: fraction, reduceMotion: reduceMotion)
  }

  func sizeThatFits(_ proposal: ProposedViewSize, nsView: BarLayerView, context: Context) -> CGSize? {
    proposal.replacingUnspecifiedDimensions()
  }
}

final class BarLayerView: NSView {
  private static let noActions: [String: any CAAction] = [
    "bounds": NSNull(), "position": NSNull(), "cornerRadius": NSNull(), "backgroundColor": NSNull(),
  ]
  private let track = CALayer()
  private let fill = CALayer()
  private var fraction: Double
  private var reduceMotion: Bool
  private var hasAnimated = false

  init(fraction: Double, reduceMotion: Bool) {
    self.fraction = fraction
    self.reduceMotion = reduceMotion
    super.init(frame: .zero)
    wantsLayer = true
    track.actions = Self.noActions
    fill.anchorPoint = CGPoint(x: 0, y: 0.5)
    fill.actions = Self.noActions
    layer?.addSublayer(track)
    layer?.addSublayer(fill)
    applyColors()
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { nil }

  override var isFlipped: Bool { true }
  override func hitTest(_ point: NSPoint) -> NSView? { nil }

  func configure(fraction: Double, reduceMotion: Bool) {
    let changed = self.fraction != fraction
    self.fraction = fraction
    self.reduceMotion = reduceMotion
    if changed { needsLayout = true }
  }

  override func layout() {
    super.layout()
    guard bounds.width > 0, bounds.height > 0 else { return }
    let radius = bounds.height / 2
    track.frame = bounds
    track.cornerRadius = radius
    let fillWidth = bounds.width * CGFloat(min(max(fraction, 0), 1))
    fill.bounds = CGRect(x: 0, y: 0, width: fillWidth, height: bounds.height)
    fill.position = CGPoint(x: 0, y: bounds.midY)
    fill.cornerRadius = radius
    if !hasAnimated {
      hasAnimated = true
      if !reduceMotion {
        let grow = CABasicAnimation(keyPath: "transform.scale.x")
        grow.fromValue = CGFloat(0)
        grow.toValue = CGFloat(1)
        grow.duration = 0.8
        grow.timingFunction = CAMediaTimingFunction(controlPoints: 0.28, 0.67, 0.32, 1)
        fill.add(grow, forKey: "grow")
      }
    }
  }

  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    applyColors()
  }

  private func applyColors() {
    effectiveAppearance.performAsCurrentDrawingAppearance {
      track.backgroundColor = Tones.ink.withAlphaComponent(0.06).cgColor
      fill.backgroundColor = Tones.ink.withAlphaComponent(0.75).cgColor
    }
  }
}
