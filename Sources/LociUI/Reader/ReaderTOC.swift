import SwiftUI

/// Minimal left-edge table of contents tick rail that expands into a frosted-glass outline on hover or click.
struct ReaderTOC: View {
  let headings: [ReadingText.Heading]
  let progress: ScrollProgressBox
  let textLength: Int
  let jump: (ReadingText.Heading) -> Void
  @State private var open = false
  @State private var hoveredTick = false
  @State private var hoveredMenu = false
  @State private var closeTask: Task<Void, Never>?

  private var baseLevel: Int { headings.map(\.level).min() ?? 1 }

  private var activeIndex: Int? {
    guard !headings.isEmpty, textLength > 0 else { return nil }
    let approxOffset = Int((progress.share * Double(textLength)).rounded())
    return headings.lastIndex { $0.offset <= approxOffset + 240 } ?? 0
  }

  var body: some View {
    HStack(alignment: .center, spacing: Spacing.xs) {
      rail
        .onHover { hovering in
          hoveredTick = hovering
          if hovering {
            closeTask?.cancel()
            withAnimation(Motion.quick) { open = true }
          } else {
            scheduleClose()
          }
        }
        .onTapGesture {
          withAnimation(Motion.quick) { open.toggle() }
        }
      if open {
        outline
          .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .leading)))
          .onHover { hovering in
            hoveredMenu = hovering
            if hovering {
              closeTask?.cancel()
            } else {
              scheduleClose()
            }
          }
      }
    }
    .padding(.leading, Spacing.xs)
    .frame(maxHeight: .infinity, alignment: .center)
  }

  private var rail: some View {
    VStack(alignment: .leading, spacing: 6) {
      ForEach(Array(headings.prefix(24).enumerated()), id: \.offset) { index, heading in
        let active = index == activeIndex
        let depth = max(0, heading.level - baseLevel)
        let width: CGFloat = depth == 0 ? 14 : depth == 1 ? 10 : 6
        Capsule()
          .fill(active ? Palette.accent : (hoveredTick || open ? Palette.inkMuted : Palette.lineStrong))
          .frame(width: active ? max(width, 14) : width, height: 2)
      }
    }
    .padding(.vertical, Spacing.s)
    .padding(.horizontal, Spacing.xxs)
    .contentShape(Rectangle())
    .help(Text(.loci("reader.toc")))
    .accessibilityLabel(Text(.loci("reader.toc")))
  }

  private var outline: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 2) {
        ForEach(Array(headings.enumerated()), id: \.offset) { index, heading in
          let active = index == activeIndex
          let depth = max(0, heading.level - baseLevel)
          Button {
            jump(heading)
            withAnimation(Motion.quick) { open = false }
          } label: {
            Text(verbatim: heading.title)
              .font(depth == 0 ? .system(size: 12.5, weight: .medium) : .system(size: 12))
              .foregroundStyle(active ? Palette.accentInk : Palette.inkMuted)
              .lineLimit(2)
              .multilineTextAlignment(.leading)
              .frame(maxWidth: .infinity, alignment: .leading)
              .padding(.leading, CGFloat(min(depth, 3)) * 10 + Spacing.xs)
              .padding(.trailing, Spacing.xs)
              .padding(.vertical, 5)
              .background(RoundedRectangle(cornerRadius: Radius.row).fill(active ? Palette.tint : .clear))
              .contentShape(Rectangle())
          }
          .buttonStyle(PressStyle())
        }
      }
      .padding(Spacing.xs)
    }
    .scrollIndicators(.never)
    .frame(width: 232)
    .frame(maxHeight: 360)
    .fixedSize(horizontal: true, vertical: false)
    .solidGlass(in: RoundedRectangle(cornerRadius: Radius.group, style: .continuous))
  }

  private func scheduleClose() {
    closeTask?.cancel()
    closeTask = Task {
      try? await Task.sleep(for: .milliseconds(220))
      guard !Task.isCancelled, !hoveredTick, !hoveredMenu else { return }
      withAnimation(Motion.quick) { open = false }
    }
  }
}
