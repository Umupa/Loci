import LociModel
import SwiftUI

/// Loci at the top, the library under it, settings at the foot.
///
/// The sidebar draws its own selection: an amber wash, the same whether or not the sidebar has keyboard
/// focus. The system's list selection follows the system accent color and turns gray when focus is
/// elsewhere.
struct Sidebar: View {
  @Environment(\.machineChoice) private var machineChoice
  @Environment(\.flights) private var flights
  @Environment(\.feedback) private var feedback
  @Binding var place: Place
  /// Whether the chat or the companion's home page is on screen.
  let lociChosen: Bool
  let chooseLoci: () -> Void

  /// The settings at the foot when the rows fit; when the window is too short for them, the rows scroll under the
  /// sidebar's button instead of pushing it out of the window.
  var body: some View {
    ViewThatFits(in: .vertical) {
      rows(spread: true)
      ScrollView { rows(spread: false) }.scrollIndicators(.never)
    }
  }

  private func rows(spread: Bool) -> some View {
    VStack(alignment: .leading, spacing: 2) {
      SidebarLoci(chosen: lociChosen, choose: chooseLoci)
        .padding(.top, 14)
        .padding(.bottom, Spacing.xs)
      SidebarLabel(text: Text(.loci("sidebar.library")))
      row(.library(nil), Text(.loci("sidebar.allItems")), symbol: Symbols.library)
      ForEach(LibraryCategory.allCases, id: \.self) { category in
        row(
          .library(category), Text(Messages.name(of: category)), symbol: Symbols.category(category),
          mark: .category(category)
        )
        .overlay {
          RoundedRectangle(cornerRadius: Radius.sidebarRow, style: .continuous)
            .fill(Palette.accent.opacity(flights?.glowing == category ? 0.32 : 0))
            .allowsHitTesting(false)
        }
        .task(id: flights?.glowing == category) {
          guard flights?.glowing == category else { return }
          try? await Task.sleep(for: .milliseconds(420))
          withAnimation(.easeOut(duration: 0.7)) { flights?.settled(category) }
        }
      }
      row(.courses(nil), Text(.loci("sidebar.courses")), symbol: Symbols.course)
      row(.browser, Text(.loci("sidebar.browser")), symbol: Symbols.browser)
      if spread { Spacer(minLength: 0) }
      SidebarLabel(text: Text(.loci("sidebar.settings")))
      row(.settings(.general), Text(.loci("settings.general")), symbol: Symbols.settings)
      row(.settings(.agents), Text(.loci("settings.agents")), symbol: Symbols.agents)
      if machineChoice?.link == nil {
        row(.settings(.models), Text(.loci("settings.models")), symbol: Symbols.models)
      }
      row(.settings(.media), Text(.loci("settings.media")), symbol: Symbols.media)
      row(.settings(.remote), Text(.loci("settings.remote")), symbol: Symbols.remote)
      if let feedback {
        SidebarRow(
          selected: false, title: Text(.loci("feedback.button")), symbol: Symbols.feedback, choose: feedback.begin)
      }
    }
    .padding(.horizontal, 10)
    .padding(.bottom, Spacing.xs)
  }

  private func row(_ target: Place, _ title: Text, symbol: String, mark: FlightMark? = nil) -> some View {
    SidebarRow(selected: place == target, title: title, symbol: symbol, mark: mark) { place = target }
  }
}

/// A destination whose symbol takes the accent when selected.
private struct SidebarRow: View {
  let selected: Bool
  let title: Text
  let symbol: String
  var mark: FlightMark?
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
        title.lineLimit(1).fontWeight(selected ? .medium : .regular)
        Spacer(minLength: 0)
      }
      .font(.system(size: 13.5))
      .foregroundStyle(Palette.ink)
      .padding(.vertical, 6)
      .padding(.horizontal, 10)
      .background(
        RoundedRectangle(cornerRadius: Radius.sidebarRow, style: .continuous).fill(
          selected ? Palette.tint : hovering ? Palette.fill : Color.clear)
      )
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .onHover { hovering = $0 }
    .accessibilityAddTraits(selected ? .isSelected : [])
  }

  private var icon: some View {
    Image(systemName: symbol)
      .font(.system(size: 14))
      .foregroundStyle(selected ? Palette.sidebarSelectedInk : Palette.sidebarInkMuted)
      .frame(width: 17, height: 17)
  }
}

/// Above a group of rows.
struct SidebarLabel: View {
  let text: Text

  var body: some View {
    text
      .font(.system(size: 11.5, weight: .medium))
      .foregroundStyle(Palette.sidebarSectionInk)
      .padding(.top, 14)
      .padding(.horizontal, 10)
      .padding(.bottom, 5)
  }
}
