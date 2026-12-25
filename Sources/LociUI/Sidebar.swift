import LociModel
import SwiftUI

/// Where the window can go: the library's categories, then the browser. In settings it turns into the sections of
/// settings, under a way out.
struct Sidebar: View {
  @Environment(\.flights) private var flights
  @Environment(\.machineChoice) private var machineChoice
  @Environment(\.reducesMotion) private var reducesMotion
  @Binding var place: Place
  /// Leaves settings for where the window was before.
  let leave: () -> Void
  /// Turns settings to a section in place, keeping the way back.
  let show: (SettingsSection) -> Void

  var body: some View {
    ZStack(alignment: .top) {
      if case .settings(let section) = place {
        settings(section).transition(Self.slide(from: .trailing))
      } else {
        library.transition(Self.slide(from: .leading))
      }
    }
    .frame(maxHeight: .infinity, alignment: .top)
    .clipped()
    .animation(reducesMotion ? nil : Motion.pageTurn, value: inSettings)
  }

  private var inSettings: Bool {
    if case .settings = place { true } else { false }
  }

  private static func slide(from edge: Edge) -> AnyTransition {
    .move(edge: edge).combined(with: .opacity)
  }

  private var library: some View {
    ScrollView {
      VStack(spacing: 2) {
        row(.library(nil), Text(.loci("sidebar.allItems")), symbol: Symbols.library)
        ForEach(LibraryCategory.allCases, id: \.self) { category in
          row(
            .library(category), Text(Messages.name(of: category)), symbol: Symbols.category(category),
            mark: .category(category)
          )
          .overlay {
            RoundedRectangle(cornerRadius: Radius.sidebarRow, style: .continuous)
              .fill(Palette.Active.fill.opacity(flights?.glowing == category ? 0.32 : 0))
              .allowsHitTesting(false)
          }
          .task(id: flights?.glowing == category) {
            guard flights?.glowing == category else { return }
            try? await Task.sleep(for: .milliseconds(420))
            withAnimation(.easeOut(duration: 0.7)) { flights?.settled(category) }
          }
        }
        row(.browser, Text(.loci("sidebar.browser")), symbol: Symbols.browser).padding(.top, Spacing.m)
      }
      .padding(.horizontal, Spacing.xs)
    }
    .scrollIndicators(.never)
    .scrollBounceBehavior(.basedOnSize)
  }

  private func settings(_ chosen: SettingsSection) -> some View {
    VStack(spacing: 2) {
      SettingsExit(leave: leave).padding(.bottom, Spacing.xs)
      ForEach(SettingsSection.shown(onAnotherMac: machineChoice?.link != nil), id: \.self) { section in
        SidebarRow(selected: section == chosen, title: Text(section.name), symbol: section.symbol) { show(section) }
      }
    }
    .padding(.horizontal, Spacing.xs)
  }

  private func row(_ target: Place, _ title: Text, symbol: String, mark: FlightMark? = nil) -> some View {
    SidebarRow(selected: place == target, title: title, symbol: symbol, mark: mark) { place = target }
  }
}

/// The head of the sidebar in settings: its name, and the arrow that leaves it.
private struct SettingsExit: View {
  let leave: () -> Void
  @State private var hovering = false

  var body: some View {
    Button(action: leave) {
      HStack(spacing: 7) {
        Image(systemName: Symbols.back)
          .font(.system(size: 13, weight: .semibold))
          .foregroundStyle(hovering ? Palette.ink : Palette.inkMuted)
          .frame(width: 18, height: 18)
        Text(.loci("sidebar.settings")).font(Typography.pageTitle).foregroundStyle(Palette.ink)
        Spacer(minLength: 0)
      }
      .padding(.horizontal, 10)
      .frame(height: 34)
      .background(
        RoundedRectangle(cornerRadius: Radius.sidebarRow, style: .continuous).fill(
          hovering ? Palette.fill : Color.clear)
      )
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .onHover { hovering = $0 }
    .help(Text(.loci("page.back")))
    .accessibilityLabel(Text(.loci("page.back")))
  }
}

/// A destination in the sidebar. The chosen one is a quiet gray, so amber stays for what is under way.
private struct SidebarRow: View {
  let selected: Bool
  let title: Text
  let symbol: String
  var mark: FlightMark?
  let choose: () -> Void
  @State private var hovering = false

  var body: some View {
    Button(action: choose) {
      HStack(spacing: 9) {
        if let mark {
          icon.flightMark(mark)
        } else {
          icon
        }
        title.lineLimit(1)
        Spacer(minLength: 0)
      }
      .font(Typography.bodyEmphasis)
      .foregroundStyle(Palette.ink.opacity(selected || hovering ? 1 : 0.82))
      .padding(.horizontal, 10)
      .frame(height: 30)
      .background(
        RoundedRectangle(cornerRadius: Radius.sidebarRow, style: .continuous).fill(
          selected ? Palette.fillStrong : hovering ? Palette.fill : Color.clear)
      )
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .onHover { hovering = $0 }
    .accessibilityAddTraits(selected ? .isSelected : [])
  }

  private var icon: some View {
    Image(systemName: symbol)
      .font(.system(size: 13.5, weight: .medium))
      .foregroundStyle(selected ? Palette.ink : Palette.inkMuted)
      .frame(width: 18, height: 18)
  }
}

/// The foot of the sidebar: settings and feedback as plain icons, the Mac being shown when there are several, and
/// the health of the library and the update button when there is something to say.
struct SidebarFoot: View {
  @Environment(\.feedback) private var feedback
  let inSettings: Bool
  /// Opens settings, or leaves them while they are open.
  let toggleSettings: () -> Void
  let health: Health?

  var body: some View {
    VStack(spacing: Spacing.xxs) {
      MachineFoot()
      HStack(spacing: 2) {
        BarButton(symbol: Symbols.settings, title: .loci("sidebar.settings"), on: inSettings, action: toggleSettings)
        if let feedback {
          BarButton(symbol: Symbols.feedback, title: .loci("feedback.button"), action: feedback.begin)
        }
        Spacer(minLength: 0)
        HealthIndicator(health: health)
        UpdateButton()
      }
      .padding(.horizontal, Spacing.xs)
    }
    .padding(.bottom, Spacing.s)
  }
}
