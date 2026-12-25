import AppKit
import LociModel
import SwiftUI

/// The kinds feedback can be, one chosen: what becomes the issue's label.
struct FeedbackKindPicker: View {
  @Binding var kind: FeedbackKind

  var body: some View {
    HStack(spacing: 6) {
      ForEach(FeedbackKind.allCases, id: \.self) { each in
        Button {
          kind = each
        } label: {
          Text(Self.name(of: each))
            .font(.system(size: 12, weight: kind == each ? .semibold : .regular))
            .foregroundStyle(kind == each ? Palette.Marked.text : Palette.inkMuted)
            .padding(.horizontal, 10)
            .frame(height: Size.feedbackChip + 4)
            .background(Capsule(style: .circular).fill(kind == each ? Palette.Marked.wash : Palette.fill))
            .overlay {
              Capsule(style: .circular)
                .strokeBorder(kind == each ? Palette.Marked.line : .clear, lineWidth: Size.hairline)
            }
        }
        .buttonStyle(PressStyle())
        .accessibilityAddTraits(kind == each ? .isSelected : [])
      }
    }
  }

  static func name(of kind: FeedbackKind) -> LocalizedStringResource {
    switch kind {
    case .bug: .loci("feedback.kindBug")
    case .feature: .loci("feedback.kindFeature")
    case .performance: .loci("feedback.kindPerformance")
    case .design: .loci("feedback.kindDesign")
    case .other: .loci("feedback.kindOther")
    }
  }
}

/// A picture pasted, dropped or chosen, with the button that takes it off.
struct FeedbackAddedPicture: View {
  let png: Data
  let remove: () -> Void

  var body: some View {
    Group {
      if let image = NSImage(data: png) {
        Image(nsImage: image).resizable().aspectRatio(contentMode: .fit)
      } else {
        Palette.fill.aspectRatio(1, contentMode: .fit)
      }
    }
    .frame(maxWidth: Size.feedbackThumbnail * 2)
    .clipShape(RoundedRectangle(cornerRadius: Radius.row, style: .continuous))
    .overlay {
      RoundedRectangle(cornerRadius: Radius.row, style: .continuous).stroke(
        Palette.lineStrong, lineWidth: Size.hairline)
    }
    .frame(height: Size.feedbackThumbnail)
    .overlay(alignment: .topTrailing) { FeedbackRemoveBadge(action: remove) }
    .transition(.scale(scale: 0.9).combined(with: .opacity))
  }
}

/// The small round ✕ on a picture's corner.
struct FeedbackRemoveBadge: View {
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      Image(systemName: Symbols.cancel)
        .font(.system(size: 8, weight: .bold))
        .foregroundStyle(Palette.canvas)
        .frame(width: 18, height: 18)
        .background(Circle().fill(Palette.ink.opacity(0.75)))
    }
    .buttonStyle(PressStyle())
    .offset(x: 6, y: -6)
    .accessibilityLabel(Text(.loci("feedback.removePicture")))
  }
}

/// A square in the row of pictures that adds one: the window's picture back, or images chosen from disk.
struct FeedbackTile: View {
  let symbol: String
  let title: Text
  let action: () -> Void
  @State private var hovering = false

  var body: some View {
    Button(action: action) {
      VStack(spacing: 6) {
        Image(systemName: symbol).font(.system(size: 16))
        title.font(.system(size: 11)).lineLimit(1)
      }
      .foregroundStyle(hovering ? Palette.ink : Palette.inkMuted)
      .frame(width: Size.feedbackThumbnail, height: Size.feedbackThumbnail)
      .background(
        RoundedRectangle(cornerRadius: Radius.row, style: .continuous).fill(hovering ? Palette.fill : Color.clear)
      )
      .overlay {
        RoundedRectangle(cornerRadius: Radius.row, style: .continuous)
          .strokeBorder(Palette.lineStrong, style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
      }
      .contentShape(Rectangle())
    }
    .buttonStyle(PressStyle())
    .onHover { hovering = $0 }
  }
}

/// Chooses images from disk.
struct FeedbackAddTile: View {
  let add: ([Data]) -> Void

  var body: some View {
    FeedbackTile(symbol: Symbols.addPicture, title: Text(.loci("feedback.addPicture"))) {
      let panel = NSOpenPanel()
      panel.allowedContentTypes = [.image]
      panel.allowsMultipleSelection = true
      guard panel.runModal() == .OK else { return }
      add(panel.urls.compactMap { NSImage(contentsOf: $0).flatMap(FeedbackImages.png) })
    }
  }
}

/// What goes with feedback besides what is written: which Loci, where the window was, and the log.
struct FeedbackChips: View {
  let place: LocalizedStringResource?
  let version: String?

  var body: some View {
    HStack(spacing: 4) {
      if let version { chip(Text(verbatim: version)) }
      if let place { chip(Text(place)) }
      chip(Text(.loci("feedback.log")))
    }
  }

  private func chip(_ text: Text) -> some View {
    text
      .font(.system(size: 11))
      .foregroundStyle(Palette.inkMuted)
      .lineLimit(1)
      .padding(.horizontal, 7)
      .frame(height: Size.feedbackChip)
      .background(Palette.fill, in: Capsule())
  }
}

/// Why feedback on the card has not become an issue, where the chips were.
struct FeedbackTrouble: View {
  let text: Text

  var body: some View {
    HStack(spacing: 6) {
      Image(systemName: Symbols.problem).foregroundStyle(Palette.inkMuted)
      text.foregroundStyle(Palette.inkMuted).lineLimit(1)
    }
    .font(.system(size: 12))
    .transition(.opacity)
  }
}

/// A capsule at the top of the window saying what became of feedback whose card is put away; an issue opens in the
/// browser when clicked. It goes by itself.
struct FeedbackNoticeView: View {
  let notice: FeedbackOutcome
  let dismiss: () -> Void
  @Environment(\.openURL) private var openURL

  var body: some View {
    Button {
      if case .opened(let issue) = notice { openURL(issue) }
      dismiss()
    } label: {
      HStack(spacing: Spacing.xs) {
        mark
        text.font(.system(size: 12.5, weight: .medium)).foregroundStyle(Palette.ink)
        if case .opened = notice {
          Image(systemName: Symbols.openExternally).font(.system(size: 10, weight: .semibold))
            .foregroundStyle(Palette.inkMuted)
        }
      }
      .padding(.horizontal, Spacing.s)
      .frame(height: Size.feedbackNotice)
      .solidGlass(in: Capsule())
      .shadow(color: .black.opacity(0.18), radius: 16, y: 8)
    }
    .buttonStyle(PressStyle())
    .padding(.top, Spacing.s)
    .task(id: notice) {
      try? await Task.sleep(for: notice == .waiting || notice == .lost ? .seconds(6) : .seconds(5))
      if !Task.isCancelled { dismiss() }
    }
  }

  @ViewBuilder private var mark: some View {
    switch notice {
    case .opened: Image(systemName: Symbols.done).foregroundStyle(Palette.ink)
    case .waiting, .lost: Image(systemName: Symbols.problem).foregroundStyle(Palette.inkMuted)
    }
  }

  private var text: Text {
    switch notice {
    case .opened(let issue): Text(.loci("feedback.opened \(issue.lastPathComponent)"))
    case .waiting: Text(.loci("feedback.waiting"))
    case .lost: Text(.loci("feedback.lost"))
    }
  }
}
