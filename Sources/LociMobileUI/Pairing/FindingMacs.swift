import LociGlance
import LociModel
import SwiftUI

/// The first screen while it looks for Macs on this network: Loci's icon with rings spreading out from it, the
/// Macs found rising as glass cards, and round glass buttons to scan or paste instead. A Mac chosen shows its code
/// between the phone and the Mac, amber once the Mac allows.
struct FindingMacs: View {
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  let pairing: FirstPairing
  let choose: (NearbyMac) -> Void
  let giveUp: () -> Void
  let scan: () -> Void
  let paste: () -> Void

  var body: some View {
    GeometryReader { proxy in
      let pairingWith = pairingMac
      ZStack(alignment: .top) {
        Backdrop()
        Beacon(spreading: pairingWith == nil, slow: pairing.stage == .found)
          .scaleEffect(pairingWith == nil ? 1 : 0.62)
          .position(x: proxy.size.width / 2, y: pairingWith == nil ? proxy.size.height * 0.3 : proxy.size.height * 0.18)
        if let chosen = pairingWith {
          CodePage(mac: chosen.mac, code: chosen.code, paired: chosen.paired)
            .position(x: proxy.size.width / 2, y: proxy.size.height * 0.42)
            .transition(.opacity)
          HStack {
            GlassCircleButton(symbol: "xmark", label: .pairing("pairing.cancel"), action: giveUp)
            Spacer(minLength: 0)
          }
          .padding(.horizontal, Metrics.gutter)
          .padding(.top, 8)
          .opacity(chosen.paired ? 0 : 1)
        } else {
          cards
            .padding(.horizontal, 24)
            .padding(.top, proxy.size.height * 0.56)
          VStack(spacing: Metrics.gap) {
            Spacer(minLength: 0)
            if let problem = pairing.problem {
              Text(problem.sentence)
                .font(Typeface.label)
                .foregroundStyle(Ink.ink)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
                .lociGlass(in: .capsule)
                .transition(.opacity)
            }
            HStack(spacing: Metrics.gap) {
              RoundGlass(symbol: "qrcode.viewfinder", label: .pairing("pairing.scan"), action: scan)
              RoundGlass(symbol: "doc.on.clipboard", label: .pairing("pairing.paste"), action: paste)
            }
          }
          .padding(.horizontal, Metrics.gutter)
          .padding(.bottom, 28)
          .transition(.opacity)
        }
      }
    }
    .animation(Motion.glide(reduced: reduceMotion), value: pairing.stage)
  }

  private struct Chosen {
    let mac: NearbyMac
    let code: PairingCode?
    let paired: Bool
  }

  private var pairingMac: Chosen? {
    switch pairing.stage {
    case .code(let mac, let code): Chosen(mac: mac, code: code, paired: false)
    case .paired(let mac, let code): Chosen(mac: mac, code: code, paired: true)
    case .looking, .found, .scanning: nil
    }
  }

  private var cards: some View {
    VStack(spacing: 12) {
      ForEach(Array(pairing.nearby.enumerated()), id: \.element.id) { index, mac in
        MacCard(mac: mac) { choose(mac) }
          .transition(
            .asymmetric(
              insertion: reduceMotion
                ? .opacity : .opacity.combined(with: .offset(y: 26)).combined(with: .scale(scale: 0.96)),
              removal: .opacity)
          )
          .animation(Motion.spring(reduced: reduceMotion).delay(Double(index) * 0.18), value: pairing.nearby)
      }
    }
    .frame(maxHeight: .infinity, alignment: .top)
  }
}

/// Loci's icon, with thin rings spreading out from it while it looks; slower once Macs are found.
private struct Beacon: View {
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  let spreading: Bool
  let slow: Bool

  var body: some View {
    ZStack {
      if spreading && !reduceMotion {
        TimelineView(.animation) { timeline in
          let period = slow ? 5.4 : 3.6
          ZStack {
            ForEach(0..<3, id: \.self) { ring in
              let phase = Self.phase(timeline.date, period: period, ring: ring)
              Circle()
                .strokeBorder(Ink.lineStrong, lineWidth: 1)
                .frame(width: 120, height: 120)
                .scaleEffect(0.7 + 2.9 * phase)
                .opacity(phase < 0.12 ? phase / 0.12 : 1 - (phase - 0.12) / 0.88)
            }
          }
        }
      }
      LociIcon()
        .frame(width: 92, height: 92)
        .clipShape(.rect(cornerRadius: 22, style: .continuous))
        .shadow(color: .black.opacity(0.35), radius: 20, y: 14)
    }
  }

  static func phase(_ date: Date, period: Double, ring: Int) -> Double {
    let turns = date.timeIntervalSinceReferenceDate / period + Double(ring) / 3
    return turns - turns.rounded(.down)
  }
}

/// A Mac found nearby: its kind, its name, and an amber arrow.
private struct MacCard: View {
  let mac: NearbyMac
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      HStack(spacing: 16) {
        Image(systemName: MacSymbol.of(mac.model))
          .font(.system(size: 26, weight: .light))
          .foregroundStyle(Ink.ink)
          .frame(width: 52, height: 52)
          .background(Ink.fill, in: .rect(cornerRadius: 14, style: .continuous))
        Text(verbatim: mac.name)
          .font(.system(size: 18, weight: .semibold))
          .foregroundStyle(Ink.ink)
          .lineLimit(1)
          .frame(maxWidth: .infinity, alignment: .leading)
        Image(systemName: "chevron.right")
          .font(.system(size: 15, weight: .bold))
          .foregroundStyle(Ink.onAccent)
          .frame(width: 34, height: 34)
          .background(Ink.accent, in: .circle)
      }
      .padding(.leading, 16)
      .padding(.trailing, 20)
      .frame(height: 78)
      .contentShape(.rect(cornerRadius: 26))
    }
    .buttonStyle(.plain)
    .lociGlass(in: .rect(cornerRadius: 26, style: .continuous), interactive: true)
  }
}

/// The phone and the Mac with a dashed line marching between them, and the code both show under them; once the Mac
/// allows, the line is solid and the code amber.
private struct CodePage: View {
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  let mac: NearbyMac
  let code: PairingCode?
  let paired: Bool

  var body: some View {
    VStack(spacing: 26) {
      HStack(spacing: 0) {
        Image(systemName: "iphone").font(.system(size: 36, weight: .ultraLight))
        TimelineView(.animation(paused: paired || reduceMotion)) { timeline in
          let phase = timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 0.9) / 0.9
          Path { path in
            path.move(to: CGPoint(x: 10, y: 10))
            path.addLine(to: CGPoint(x: 110, y: 10))
          }
          .stroke(
            paired ? AnyShapeStyle(Ink.accent) : AnyShapeStyle(Ink.inkFaint),
            style: StrokeStyle(
              lineWidth: paired ? 2 : 1.6, lineCap: .round, dash: paired ? [] : [1, 7],
              dashPhase: reduceMotion ? 0 : -16 * phase))
        }
        .frame(width: 120, height: 20)
        Image(systemName: MacSymbol.of(mac.model)).font(.system(size: 44, weight: .ultraLight))
      }
      .foregroundStyle(Ink.ink)
      HStack(spacing: 10) {
        ForEach(Array((code?.digits ?? "    ").enumerated()), id: \.offset) { index, digit in
          Text(verbatim: String(digit))
            .font(.system(size: 40, weight: .semibold, design: .monospaced))
            .foregroundStyle(paired ? Ink.onAccent : Ink.ink)
            .frame(width: 62, height: 78)
            .background(
              RoundedRectangle(cornerRadius: 18, style: .continuous).fill(
                paired ? AnyShapeStyle(Ink.accent) : AnyShapeStyle(Ink.card))
            )
            .shadow(color: .black.opacity(0.18), radius: 12, y: 8)
            .opacity(code == nil ? 0 : 1)
            .offset(y: code == nil ? 10 : 0)
            .animation(Motion.spring(reduced: reduceMotion).delay(Double(index) * 0.06), value: code)
            .animation(Motion.glide(reduced: reduceMotion), value: paired)
        }
      }
      .accessibilityElement(children: .ignore)
      .accessibilityLabel(Text(verbatim: code?.digits ?? ""))
    }
  }
}

/// A round glass button with a symbol.
struct RoundGlass: View {
  let symbol: String
  let label: LocalizedStringResource
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      Image(systemName: symbol)
        .font(.system(size: 22, weight: .regular))
        .foregroundStyle(Ink.ink)
        .frame(width: 56, height: 56)
        .contentShape(.circle)
    }
    .buttonStyle(.plain)
    .lociGlass(in: .circle, interactive: true)
    .accessibilityLabel(Text(label))
  }
}

/// Loci's app icon.
struct LociIcon: View {
  var body: some View {
    (Self.drawing ?? Image(systemName: "square.fill"))
      .resizable()
      .scaledToFill()
      .accessibilityHidden(true)
  }

  @MainActor private static let drawing: Image? = Bundle.module.url(forResource: "loci-icon", withExtension: "png")
    .flatMap { try? Data(contentsOf: $0) }
    .flatMap(Picture.image)
}
