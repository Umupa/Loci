import LociModel
import LociReaderKit
import SwiftUI

/// What floats over a book's pages: going back from a followed link, the table of contents and the reading
/// settings at the top, and the bar across the whole book at the foot.
struct BookChrome: View {
  let reader: BookReader
  @Binding var size: Int
  @Binding var spacing: BookSettings.Spacing
  @Binding var face: BookSettings.Face
  @Binding var flow: BookFlow
  @State private var showingContents = false
  @State private var showingSettings = false

  var body: some View {
    VStack(spacing: 0) {
      HStack(spacing: Spacing.xxs) {
        Spacer()
        if reader.back != nil {
          Button {
            Task { await reader.goBack() }
          } label: {
            Label {
              Text(.loci("book.back"))
            } icon: {
              Image(systemName: Symbols.followedBack)
            }
            .font(Typography.body)
          }
          .buttonStyle(QuietButtonStyle())
          .transition(.opacity)
        }
        IconButton(symbol: Symbols.contents, title: .loci("book.contents")) { showingContents.toggle() }
          .disabled(reader.contents.toc.isEmpty)
          .opacity(reader.contents.toc.isEmpty ? 0.38 : 1)
          .popover(isPresented: $showingContents, arrowEdge: .bottom) {
            BookContentsList(reader: reader) { showingContents = false }
          }
        IconButton(symbol: Symbols.textSize, title: .loci("book.settings"), glyphLocale: Symbols.latinGlyphs) {
          showingSettings.toggle()
        }
        .popover(isPresented: $showingSettings, arrowEdge: .bottom) {
          BookSettingsForm(size: $size, spacing: $spacing, face: $face, flow: $flow)
        }
      }
      .padding(.horizontal, Spacing.m)
      .padding(.top, 14)
      .frame(height: BookPageStyle.top, alignment: .top)
      Spacer()
      BookProgressBar(reader: reader)
        .padding(.horizontal, reader.style.margin)
        .frame(height: BookPageStyle.top)
    }
    .animation(Motion.quick, value: reader.back)
  }
}

/// The book's own table of contents, its levels indented, the entry being read marked.
struct BookContentsList: View {
  let reader: BookReader
  let chose: () -> Void

  var body: some View {
    if reader.contents.toc.isEmpty {
      Text(.loci("book.noContents"))
        .font(Typography.body)
        .foregroundStyle(Palette.inkMuted)
        .frame(width: 240, height: 120)
    } else {
      let current = reader.contents.toc.lastIndex { $0.chapter <= reader.chapter }
      ScrollViewReader { scroller in
        ScrollView {
          LazyVStack(alignment: .leading, spacing: 0) {
            ForEach(Array(reader.contents.toc.enumerated()), id: \.offset) { index, entry in
              Button {
                chose()
                Task { await reader.show(entry) }
              } label: {
                Text(verbatim: entry.title)
                  .font(entry.depth == 0 ? Typography.bodyEmphasis : Typography.body)
                  .foregroundStyle(index == current ? Palette.Marked.text : Palette.inkMuted)
                  .lineLimit(2)
                  .frame(maxWidth: .infinity, alignment: .leading)
                  .padding(.leading, CGFloat(entry.depth) * Spacing.m)
                  .padding(.vertical, 7)
                  .padding(.horizontal, Spacing.s)
                  .background(
                    RoundedRectangle(cornerRadius: Radius.row).fill(index == current ? Palette.Marked.wash : .clear)
                  )
                  .contentShape(Rectangle())
              }
              .buttonStyle(PressStyle())
              .id(index)
            }
          }
          .padding(Spacing.xs)
        }
        .onAppear { if let current { scroller.scrollTo(current, anchor: .center) } }
      }
      .frame(width: 300, height: 420)
    }
  }
}

/// Size, line spacing, face and flow, for every book.
struct BookSettingsForm: View {
  @Binding var size: Int
  @Binding var spacing: BookSettings.Spacing
  @Binding var face: BookSettings.Face
  @Binding var flow: BookFlow

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.s) {
      HStack(spacing: Spacing.s) {
        IconButton(symbol: Symbols.textSmaller, title: .loci("book.smaller"), glyphLocale: Symbols.latinGlyphs) {
          size = max(BookSettings.sizes.lowerBound, size - 1)
        }
        .disabled(size <= BookSettings.sizes.lowerBound)
        Text(verbatim: "\(size)")
          .font(Typography.body.monospacedDigit())
          .foregroundStyle(Palette.ink)
          .frame(maxWidth: .infinity)
        IconButton(symbol: Symbols.textLarger, title: .loci("book.larger"), glyphLocale: Symbols.latinGlyphs) {
          size = min(BookSettings.sizes.upperBound, size + 1)
        }
        .disabled(size >= BookSettings.sizes.upperBound)
      }
      BookChoicePicker(
        selection: $spacing,
        options: BookSettings.Spacing.allCases.map { ($0, $0.name) })
      BookChoicePicker(
        selection: $face,
        options: BookSettings.Face.allCases.map { ($0, $0.name) })
      BookChoicePicker(
        selection: $flow,
        options: BookFlow.allCases.map { ($0, $0.name) })
    }
    .padding(Spacing.m)
    .frame(width: 240)
  }
}

/// Full-width capsule picker matching `CapsulePicker`, dividing the popover's width evenly across choices.
private struct BookChoicePicker<Value: Hashable>: View {
  @Binding var selection: Value
  let options: [(value: Value, title: LocalizedStringResource)]
  @Namespace private var thumb

  var body: some View {
    HStack(spacing: 2) {
      ForEach(options, id: \.value) { option in
        let chosen = option.value == selection
        Button {
          withAnimation(Motion.quick) { selection = option.value }
        } label: {
          Text(option.title)
            .font(.system(size: 13, weight: chosen ? .medium : .regular))
            .foregroundStyle(chosen ? Palette.ink : Palette.inkMuted)
            .lineLimit(1)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, Spacing.xs)
            .padding(.vertical, 5)
            .background {
              if chosen {
                Capsule(style: .circular)
                  .fill(Palette.thumb)
                  .shadow(color: Palette.warmShadow.opacity(0.08), radius: 2, y: 1)
                  .matchedGeometryEffect(id: "thumb", in: thumb)
              }
            }
            .contentShape(Capsule(style: .circular))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(chosen ? .isSelected : [])
      }
    }
    .padding(2)
    .background(Capsule(style: .circular).fill(Palette.fillStrong))
  }
}

/// A line across the whole book, filled as far as the page; dragging it shows which chapter is under the finger
/// and letting go jumps there.
struct BookProgressBar: View {
  let reader: BookReader
  @State private var dragging: Double?
  @State private var hovering = false

  var body: some View {
    let share = dragging ?? reader.share.value
    let active = hovering || dragging != nil
    HStack(spacing: Spacing.s) {
      GeometryReader { frame in
        let x = frame.size.width * share
        ZStack(alignment: .leading) {
          Capsule().fill(Palette.fillStrong).frame(height: 3)
          Capsule()
            .fill(Palette.Active.fill.opacity(active ? 1 : 0.7))
            .frame(width: max(3, x), height: 3)
          Circle()
            .fill(Palette.Active.fill)
            .frame(width: 11, height: 11)
            .offset(x: x - 5.5)
            .opacity(active ? 1 : 0)
          if let dragging, let title = title(at: dragging) {
            let half = min(110, frame.size.width / 2)
            let clampedX = min(max(x, half), frame.size.width - half)
            Text(verbatim: title)
              .font(Typography.body)
              .foregroundStyle(Palette.ink)
              .lineLimit(1)
              .truncationMode(.tail)
              .padding(.horizontal, Spacing.s)
              .padding(.vertical, 5)
              .background(Capsule(style: .circular).fill(Palette.floating))
              .overlay(Capsule(style: .circular).strokeBorder(Palette.line))
              .frame(maxWidth: 220)
              .position(x: clampedX, y: frame.size.height / 2 - 24)
          }
        }
        .frame(maxHeight: .infinity)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .gesture(
          DragGesture(minimumDistance: 0)
            .onChanged { dragging = min(max($0.location.x / max(frame.size.width, 1), 0), 1) }
            .onEnded { _ in
              guard let dragging else { return }
              self.dragging = nil
              Task { await reader.show(share: Fraction(dragging)) }
            })
      }
      Text(share, format: .percent.precision(.fractionLength(0)))
        .font(Typography.caption.monospacedDigit())
        .foregroundStyle(active ? Palette.ink : Palette.inkMuted)
        .frame(minWidth: 32, alignment: .trailing)
    }
    .accessibilityElement()
    .accessibilityLabel(Text(.loci("book.progress")))
    .accessibilityValue(Text(share, format: .percent.precision(.fractionLength(0))))
  }

  private func title(at share: Double) -> String? {
    reader.contents.place(of: Fraction(share)).flatMap { reader.contents.entry(for: $0.chapter)?.title }
  }
}
