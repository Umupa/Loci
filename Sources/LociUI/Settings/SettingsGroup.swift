import SwiftUI

/// A page of settings: the section's name level with the window's buttons, over grouped lists in a column.
struct SettingsPage<Content: View>: View {
  /// Wider for a page with a table in it.
  var width = Size.settingsWidth
  @ViewBuilder let content: Content
  /// The room inside the scroll view, short of its scroller where one shows.
  @State private var scrolledWidth: CGFloat = 0

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 22) { content }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, Spacing.xl)
        .padding(.top, Size.pageBar + Spacing.xs)
        .padding(.bottom, 60)
        .frame(maxWidth: width)
        .frame(maxWidth: .infinity)
        .onGeometryChange(for: CGFloat.self) {
          $0.size.width
        } action: {
          scrolledWidth = $0
        }
    }
    .underTopBar()
    .overlay(alignment: .topLeading) { SettingsTitle(columnLeading: columnLeading) }
    .background(Palette.canvas)
  }

  /// Where the column's groups start, from the card's leading edge.
  private var columnLeading: CGFloat {
    max(0, (scrolledWidth - width) / 2) + Spacing.xl
  }
}

/// The name of the section on screen, over the column. With the sidebar away it is a menu of the other sections.
private struct SettingsTitle: View {
  let columnLeading: CGFloat
  @Environment(\.settingsSection) private var section
  @Environment(\.showSettings) private var show
  @Environment(\.settingsInSidebar) private var inSidebar
  @Environment(\.machineChoice) private var machineChoice
  @Environment(\.topBarLeading) private var leading

  var body: some View {
    Group {
      if inSidebar {
        Text(section.name).padding(.horizontal, Self.menuPadding)
      } else {
        Menu {
          ForEach(SettingsSection.shown(onAnotherMac: machineChoice?.link != nil), id: \.self) { each in
            Toggle(isOn: Binding(get: { each == section }, set: { _ in show(each) })) {
              Label {
                Text(each.name)
              } icon: {
                Image(systemName: each.symbol)
              }
            }
          }
        } label: {
          BarFace(wide: true) {
            HStack(spacing: 6) {
              Text(section.name)
              Image(systemName: Symbols.unfold).font(.system(size: 10, weight: .semibold))
                .foregroundStyle(Palette.inkFaint)
            }
            .foregroundStyle(Palette.ink)
          }
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
      }
    }
    .font(Typography.pageTitle)
    .foregroundStyle(Palette.ink)
    .frame(height: Size.iconButton)
    .padding(.leading, max(columnLeading, leading + Spacing.s))
    .padding(.top, Size.topBarTop)
  }

  /// The room `BarFace` keeps beside words, so the name stands over the rows' text with or without a menu.
  private static let menuPadding: CGFloat = 10
}

/// A titled group of rows on a card, with thin lines between them.
struct SettingsGroup<Content: View>: View {
  /// `nil` for a list that needs no name, such as the only one on its page.
  let title: LocalizedStringResource?
  /// Where the line between rows starts: under the text, past a leading mark when rows have one.
  var inset: CGFloat = 12
  @ViewBuilder let content: Content

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      if let title {
        Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.ink).padding(.leading, 10)
      }
      VStack(spacing: 0) {
        Group(subviews: content) { rows in
          ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
            if index > 0 {
              Rectangle().fill(Palette.lineStrong).frame(height: Size.hairline).padding(.leading, inset)
            }
            row
          }
        }
      }
      .background(RoundedRectangle(cornerRadius: Radius.group, style: .continuous).fill(Palette.surface))
      .overlay {
        RoundedRectangle(cornerRadius: Radius.group, style: .continuous).strokeBorder(
          Palette.line, lineWidth: Size.hairline)
      }
      .clipShape(RoundedRectangle(cornerRadius: Radius.group, style: .continuous))
    }
  }
}

/// One row of a settings group.
struct SettingsRow<Leading: View, Trailing: View>: View {
  @ViewBuilder let leading: Leading
  @ViewBuilder let trailing: Trailing

  var body: some View {
    HStack(spacing: 10) {
      leading
      Spacer(minLength: Spacing.s)
      trailing
    }
    .font(.system(size: 13))
    .foregroundStyle(Palette.ink)
    .padding(.horizontal, 12)
    .padding(.vertical, 8)
    .frame(minHeight: 44)
  }
}

/// A push button as System Settings draws one in a row: the words on a light face with a hairline around it.
struct PushStyle: ButtonStyle {
  @Environment(\.isEnabled) private var isEnabled

  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .font(.system(size: 12.5, weight: .medium))
      .foregroundStyle(isEnabled ? Palette.ink : Palette.inkFaint)
      .padding(.horizontal, 11)
      .frame(height: 22)
      .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(isEnabled ? Palette.thumb : Palette.fill))
      .overlay {
        RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Palette.lineStrong, lineWidth: Size.hairline)
      }
      .shadow(color: .black.opacity(isEnabled ? 0.1 : 0), radius: 1, y: 1)
      .scaleEffect(configuration.isPressed ? Motion.pressScale : 1)
      .animation(Motion.quick, value: configuration.isPressed)
  }
}
