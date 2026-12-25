import LociModel
import SwiftUI

/// One paired Mac, from the settings hub: the phone and the Mac with the route between them, the Mac's name, how
/// the phone may reach it, and forgetting it.
struct MacSheet: View {
  @Environment(\.macControl) private var control
  @Environment(\.dismiss) private var dismiss
  let mac: MacState
  @State private var reach: Reach
  @State private var relayText = ""
  @State private var relayInvalid = false

  init(mac: MacState) {
    self.mac = mac
    _reach = State(initialValue: mac.reach)
  }

  var body: some View {
    VStack(spacing: 0) {
      RouteScene(route: mac.link.route, model: mac.machine.model)
        .frame(height: 190)
      Text(verbatim: mac.machine.name)
        .font(.system(size: 26, weight: .semibold, design: .serif))
        .foregroundStyle(Ink.ink)
        .lineLimit(1)
        .padding(.top, 4)
        .padding(.bottom, 22)
      Picker(selection: $reach) {
        Text(.mobile("mac.reach.automatic")).tag(Reach.automatic)
        Text(.mobile("mac.reach.localOnly")).tag(Reach.localOnly)
      } label: {
        Text(.mobile("mac.reach"))
      }
      .pickerStyle(.segmented)
      .controlSize(.large)
      .disabled(control == nil)
      .onChange(of: reach) { _, chosen in control?.setReach(chosen, mac.machine.id) }
      if reach == .automatic {
        relayField
          .padding(.top, 12)
      }
      Button {
        control?.remove(mac.machine.id)
        dismiss()
      } label: {
        Text(.mobile("mac.remove"))
          .font(.system(size: 17, weight: .medium))
          .foregroundStyle(Ink.rise)
          .frame(maxWidth: .infinity)
          .frame(height: 52)
          .background(Ink.fill, in: .rect(cornerRadius: Metrics.nestCorner, style: .continuous))
          .contentShape(.rect)
      }
      .buttonStyle(.plain)
      .disabled(control == nil)
      .padding(.top, 14)
    }
    .padding(.horizontal, 24)
    .padding(.top, 14)
    .padding(.bottom, 12)
    .task(id: mac.machine.id) {
      if let url = await control?.relayURL(mac.machine.id) {
        relayText = url.absoluteString
      }
    }
  }

  private var relayField: some View {
    HStack(spacing: 10) {
      Text(.mobile("mac.relay"))
        .font(Typeface.small.weight(.medium))
        .foregroundStyle(Ink.inkMuted)
      TextField(text: $relayText, prompt: Text(.mobile("mac.relayDefault"))) {
        Text(.mobile("mac.relay"))
      }
      .font(Typeface.monoSmall)
      .foregroundStyle(Ink.ink)
      .multilineTextAlignment(.trailing)
      .autocorrectionDisabled()
      #if canImport(UIKit)
        .textInputAutocapitalization(.never)
        .keyboardType(.URL)
      #endif
      .submitLabel(.done)
      .disabled(control == nil)
      .onChange(of: relayText) { _, _ in relayInvalid = false }
      .onSubmit { commitRelay() }
      if !relayText.isEmpty {
        Button {
          relayText = ""
          relayInvalid = false
          commitRelay()
        } label: {
          Image(systemName: "xmark.circle.fill")
            .font(.system(size: 15))
            .foregroundStyle(Ink.inkFaint)
        }
        .buttonStyle(.plain)
        .disabled(control == nil)
        .accessibilityLabel(Text(.mobile("library.clear")))
      }
    }
    .padding(.horizontal, 14)
    .frame(height: 46)
    .background(Ink.fill, in: .rect(cornerRadius: Metrics.nestCorner, style: .continuous))
    .overlay(
      RoundedRectangle(cornerRadius: Metrics.nestCorner, style: .continuous)
        .strokeBorder(relayInvalid ? Ink.rise : Ink.line, lineWidth: relayInvalid ? 1 : Metrics.hairline)
    )
  }

  private func commitRelay() {
    guard let control else { return }
    let trimmed = relayText.trimmingCharacters(in: .whitespacesAndNewlines)
    if !trimmed.isEmpty, (try? RelaySettings.parseURL(trimmed)) == nil {
      relayInvalid = true
      return
    }
    relayInvalid = false
    let id = mac.machine.id
    Task {
      if let normalized = try? await control.setRelayURL(trimmed.isEmpty ? nil : trimmed, id) {
        relayText = normalized.absoluteString
      } else if trimmed.isEmpty {
        relayText = ""
      }
    }
  }
}

/// The phone on the left, the Mac on the right, and the route between them: straight over a pool of amber when
/// they share a network, straight through a tube with no pool when through a tunnel, arcing over the globe through
/// the relay, broken with the Mac faded when it cannot be reached. A dot runs along the route; it changes with the
/// network.
struct RouteScene: View {
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.scenePhase) private var scenePhase
  let route: Route?
  let model: MachineModel

  static let size = CGSize(width: 346, height: 190)
  static let direct = Wire(from: CGPoint(x: 86, y: 128), to: CGPoint(x: 260, y: 128))
  static let relay = Wire(
    from: CGPoint(x: 80, y: 104), to: CGPoint(x: 266, y: 104), through: CGPoint(x: 110, y: 20),
    CGPoint(x: 236, y: 20))

  var body: some View {
    ZStack(alignment: .topLeading) {
      Ellipse()
        .fill(Ink.glowTop)
        .frame(width: 320, height: 92)
        .position(x: 173, y: 128)
        .opacity(route == .direct ? 1 : 0)
      Self.direct.path
        .trim(from: 0, to: isStraight ? 1 : 0)
        .stroke(Ink.accent, style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
      Capsule(style: .circular)
        .stroke(Ink.inkMuted, lineWidth: 1.4)
        .frame(width: 66, height: 22)
        .scaleEffect(route == .tunnel ? 1 : 0.6)
        .opacity(route == .tunnel ? 1 : 0)
        .position(x: 173, y: 128)
      Self.relay.path
        .stroke(Ink.inkFaint, style: StrokeStyle(lineWidth: 2.4, lineCap: .round, dash: [0.5, 7]))
        .opacity(route == .relay ? 1 : 0)
      broken.opacity(route == nil ? 1 : 0)
      Image(systemName: "globe")
        .font(.system(size: 22, weight: .light))
        .foregroundStyle(Ink.inkMuted)
        .frame(width: 40, height: 40)
        .background(Circle().fill(Ink.card))
        .overlay { Circle().strokeBorder(Ink.line, lineWidth: 1) }
        .scaleEffect(route == .relay ? 1 : 0.6)
        .opacity(route == .relay ? 1 : 0)
        .position(x: 173, y: 38)
      pulse
      Image(systemName: "iphone")
        .font(.system(size: 50, weight: .ultraLight))
        .foregroundStyle(Ink.ink)
        .position(x: 57, y: 128)
      Image(systemName: MacSymbol.of(model))
        .font(.system(size: 62, weight: .ultraLight))
        .foregroundStyle(Ink.ink)
        .opacity(route == nil ? 0.35 : 1)
        .position(x: 292, y: 128)
    }
    .frame(width: Self.size.width, height: Self.size.height)
    .frame(maxWidth: .infinity)
    .animation(reduceMotion ? nil : .spring(duration: 0.8, bounce: 0.2), value: route)
    .accessibilityHidden(true)
  }

  private var isStraight: Bool { route == .direct || route == .tunnel }

  private var broken: some View {
    Path { path in
      path.move(to: CGPoint(x: 92, y: 128))
      path.addLine(to: CGPoint(x: 138, y: 128))
      path.move(to: CGPoint(x: 208, y: 128))
      path.addLine(to: CGPoint(x: 254, y: 128))
    }
    .stroke(Ink.inkFaint, style: StrokeStyle(lineWidth: 2, lineCap: .round))
  }

  private var pulse: some View {
    TimelineView(
      .animation(
        minimumInterval: 1.0 / 30.0,
        paused: reduceMotion || route == nil || scenePhase != .active)
    ) { timeline in
      Canvas { context, _ in
        guard let route else { return }
        let wire = route == .relay ? Self.relay : Self.direct
        let progress = RoutePulse.progress(route, at: timeline.date, reduced: reduceMotion)
        RouteMark.dot(
          at: wire.point(at: progress), radius: 3.4, in: context,
          with: .style(route == .relay ? Ink.inkMuted : Ink.accent))
      }
    }
    .frame(width: Self.size.width, height: Self.size.height)
  }
}

/// A Mac's kind as its symbol.
enum MacSymbol {
  static func of(_ model: MachineModel) -> String {
    switch model {
    case .laptop: "laptopcomputer"
    case .mini: "macmini"
    case .iMac, .other: "desktopcomputer"
    case .studio: "macstudio"
    case .pro: "macpro.gen3"
    }
  }
}
