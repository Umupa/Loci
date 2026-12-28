import LociModel
import SwiftUI

/// Where the window can go: the library's categories and the browser, all at one level.
struct Sidebar: View {
  @Environment(\.flights) private var flights
  @Binding var place: Place

  var body: some View {
    ScrollView {
      VStack(spacing: 1) {
        row(.library(nil), Text(.loci("sidebar.allItems")), symbol: Symbols.allItems)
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
        row(.browser, Text(.loci("sidebar.browser")), symbol: Symbols.browser)
      }
      .padding(.horizontal, Spacing.xs)
    }
    .frame(maxHeight: .infinity, alignment: .top)
    .scrollIndicators(.never)
    .scrollBounceBehavior(.basedOnSize)
  }

  private func row(_ target: Place, _ title: Text, symbol: String, mark: FlightMark? = nil) -> some View {
    SidebarRow(selected: place == target, title: title, symbol: symbol, mark: mark) { place = target }
  }
}

/// A destination in the sidebar. The chosen one is a quiet gray, so amber stays for what is under way.
struct SidebarRow: View {
  let selected: Bool
  let title: Text
  let symbol: String
  var mark: FlightMark?
  var height: CGFloat = 30
  let choose: () -> Void
  @State private var hovering = false

  var body: some View {
    Button(action: choose) {
      HStack(spacing: 10) {
        if let mark {
          icon.flightMark(mark)
        } else {
          icon
        }
        title.lineLimit(1)
        Spacer(minLength: 0)
      }
      .font(selected ? Typography.bodyEmphasis : Typography.body)
      .foregroundStyle(Palette.ink.opacity(selected || hovering ? 1 : 0.8))
      .padding(.horizontal, 10)
      .frame(height: height)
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
      .font(.system(size: 14, weight: .regular))
      .foregroundStyle(selected ? Palette.ink : Palette.inkMuted)
      .frame(width: 18, height: 18)
  }
}

/// The foot of the sidebar: settings, which open upward into their sections, feedback beside them, and under them
/// the Mac being shown when there are several. The health of the library and the update button sit in the settings
/// row when there is something to say. The column around it animates the opening, so the rows above and the
/// settings row move as one.
struct SidebarFoot: View {
  @Environment(\.machineChoice) private var machineChoice
  @Environment(\.feedback) private var feedback
  let place: Place
  /// Opens settings, or leaves them while they are open.
  let toggleSettings: () -> Void
  /// Turns settings to a section in place, keeping the way back.
  let show: (SettingsSection) -> Void
  let health: Health?

  private var chosen: SettingsSection? {
    if case .settings(let section) = place { section } else { nil }
  }

  var body: some View {
    VStack(spacing: Spacing.xxs) {
      if let chosen {
        SettingsTree(
          sections: SettingsSection.shown(onAnotherMac: machineChoice?.link != nil), chosen: chosen, show: show
        )
        .transition(.asymmetric(insertion: .opacity.combined(with: .offset(y: 6)), removal: .opacity))
      }
      HStack(spacing: Spacing.xxs) {
        SettingsSwitch(open: chosen != nil, toggle: toggleSettings, health: health)
        if let feedback {
          BarButton(symbol: Symbols.feedback, title: .loci("feedback.button"), action: feedback.begin)
        }
      }
      MachineFoot()
    }
    .padding(.horizontal, Spacing.xs)
    .padding(.bottom, Spacing.s)
  }
}

/// The sections of settings, hung from a thin line above the settings row.
private struct SettingsTree: View {
  let sections: [SettingsSection]
  let chosen: SettingsSection
  let show: (SettingsSection) -> Void

  var body: some View {
    VStack(spacing: 1) {
      ForEach(sections, id: \.self) { section in
        SidebarRow(selected: section == chosen, title: Text(section.name), symbol: section.symbol, height: 28) {
          show(section)
        }
      }
    }
    .padding(.leading, 18)
    .overlay(alignment: .leading) {
      Rectangle().fill(Palette.lineStrong).frame(width: Size.hairline).padding(.leading, 19).padding(.vertical, 4)
    }
    .padding(.bottom, Spacing.xxs)
  }
}

/// The settings row: a gear, the word, and a chevron that points the way the sections will move. Open, it lifts
/// onto a card.
private struct SettingsSwitch: View {
  let open: Bool
  let toggle: () -> Void
  let health: Health?
  @State private var hovering = false

  var body: some View {
    Button(action: toggle) {
      HStack(spacing: 10) {
        Image(systemName: Symbols.settings)
          .font(.system(size: 14, weight: .regular))
          .foregroundStyle(open ? Palette.ink : Palette.inkMuted)
          .frame(width: 18, height: 18)
        Text(.loci("sidebar.settings")).lineLimit(1)
        Spacer(minLength: 0)
        Image(systemName: Symbols.unfold)
          .font(.system(size: 10, weight: .semibold))
          .foregroundStyle(Palette.inkFaint)
          .rotationEffect(.degrees(open ? 180 : 0))
          .opacity(open || hovering ? 1 : 0)
      }
      .font(Typography.body)
      .foregroundStyle(Palette.ink.opacity(open || hovering ? 1 : 0.8))
      .padding(.horizontal, 10)
      .frame(height: 34)
      .background {
        RoundedRectangle(cornerRadius: Radius.sidebarRow + 2, style: .continuous)
          .fill(open ? Palette.surface : hovering ? Palette.fill : Color.clear)
          .shadow(color: Palette.liftShadow.opacity(open ? 0.5 : 0), radius: 3, y: 1)
      }
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .onHover { hovering = $0 }
    .overlay(alignment: .trailing) {
      HStack(spacing: Spacing.xxs) {
        HealthIndicator(health: health)
        UpdateButton()
      }
      .padding(.trailing, 28)
    }
    .accessibilityAddTraits(open ? .isSelected : [])
    .help(Text(.loci("sidebar.settings")))
  }
}
