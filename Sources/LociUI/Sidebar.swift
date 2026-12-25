import LociModel
import SwiftUI

/// The library's categories. Everything else the window can go to is in the foot.
struct Sidebar: View {
  @Environment(\.flights) private var flights
  @Binding var place: Place

  var body: some View {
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
      }
      .padding(.horizontal, Spacing.xs)
    }
    .scrollIndicators(.never)
    .scrollBounceBehavior(.basedOnSize)
  }

  private func row(_ target: Place, _ title: Text, symbol: String, mark: FlightMark? = nil) -> some View {
    SidebarRow(selected: place == target, title: title, symbol: symbol, mark: mark) { place = target }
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

/// The foot of the sidebar: the browser, feedback and settings as plain icons, the Mac being shown when there are
/// several, and the update button when there is something to say.
struct SidebarFoot: View {
  @Environment(\.feedback) private var feedback
  @Binding var place: Place
  let health: Health?

  var body: some View {
    VStack(spacing: Spacing.xxs) {
      MachineFoot()
      HStack(spacing: 2) {
        icon(Symbols.settings, .loci("sidebar.settings"), on: isSettings) { place = .settings(.general) }
        icon(Symbols.browser, .loci("sidebar.browser"), on: place == .browser) { place = .browser }
        if let feedback {
          icon(Symbols.feedback, .loci("feedback.button"), on: false, choose: feedback.begin)
        }
        Spacer(minLength: 0)
        HealthIndicator(health: health)
        UpdateButton()
      }
      .padding(.horizontal, Spacing.xs)
    }
    .padding(.bottom, Spacing.s)
  }

  private var isSettings: Bool {
    if case .settings = place { true } else { false }
  }

  private func icon(
    _ symbol: String, _ title: LocalizedStringResource, on: Bool, choose: @escaping () -> Void
  ) -> some View {
    BarButton(symbol: symbol, title: title, on: on, action: choose)
  }
}
