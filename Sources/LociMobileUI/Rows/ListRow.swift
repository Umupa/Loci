import LociGlance
import LociModel
import SwiftUI

/// A list's lines, each on its own soft card. Lines the person did not want to see again are left out and
/// pinned ones come first. Holding a line offers to ask about it, to pin it, or to not see it again.
struct ListRow: View {
  @Environment(\.panelContext) private var context
  @Environment(\.panelKey) private var key
  let lines: [PanelListItem]

  var body: some View {
    VStack(spacing: 8) {
      ForEach(Array(MarkedLines(lines, marks: context.marks[key] ?? [:]).shown.enumerated()), id: \.offset) {
        _, marked in
        ListLine(line: marked.line, mark: marked.mark)
      }
    }
  }
}

/// A list's lines as they are shown: without the hidden ones, the pinned ones first.
struct MarkedLines: Equatable {
  struct Line: Equatable {
    let line: PanelListItem
    let mark: PanelLineMark
  }

  let shown: [Line]

  init(_ lines: [PanelListItem], marks: [PanelLineKey: PanelLineMark]) {
    guard !marks.isEmpty else {
      shown = lines.map { Line(line: $0, mark: PanelLineMark()) }
      return
    }
    let marked = lines.map { Line(line: $0, mark: marks[PanelLineKey($0)] ?? PanelLineMark()) }
      .filter { !$0.mark.hidden }
    shown = marked.filter(\.mark.pinned) + marked.filter { !$0.mark.pinned }
  }
}

private struct ListLine: View {
  @Environment(MobileShell.self) private var shell
  @Environment(\.host) private var host
  @Environment(\.openURL) private var openURL
  @Environment(\.panelRef) private var ref
  @Environment(\.mac) private var mac
  @Environment(\.companionName) private var companion
  let line: PanelListItem
  let mark: PanelLineMark

  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      HStack(alignment: .firstTextBaseline, spacing: 10) {
        if let number = line.number {
          Text(verbatim: "\(number)").font(Typeface.mono).foregroundStyle(Ink.accentInk)
        }
        Text(verbatim: line.title).font(Typeface.line).foregroundStyle(Ink.ink)
          .frame(maxWidth: .infinity, alignment: .leading)
          .fixedSize(horizontal: false, vertical: true)
        if mark.pinned {
          Image(systemName: "pin.fill").font(.system(size: 11)).foregroundStyle(Ink.accent)
        }
        if let at = line.at {
          Text(verbatim: at).font(Typeface.small).foregroundStyle(Ink.inkFaint).lineLimit(1).fixedSize()
        }
      }
      if let detail = mark.note ?? line.subtitle {
        Text(verbatim: detail).font(Typeface.small).foregroundStyle(Ink.inkFaint).lineLimit(2)
      }
      if let progress = line.progress {
        ProgressLine(fraction: progress).padding(.top, 4)
      }
    }
    .padding(.horizontal, 16)
    .padding(.vertical, 11)
    .frame(maxWidth: .infinity, alignment: .leading)
    .nestFace()
    .contentShape(.rect(cornerRadius: Metrics.nestCorner))
    .onTapGesture { if let link = line.link, link.isWebLink { openURL(link) } }
    .pointerHighlight()
    .contextMenu {
      if mac?.isOffline != true {
        Button {
          shell.ask(about: line.title)
        } label: {
          Label(.mobile("line.ask \(companion)"), systemImage: "text.bubble")
        }
        Button {
          mark { $0.pinned.toggle() }
        } label: {
          Label(
            mark.pinned ? .mobile("line.unpin") : .mobile("line.pin"), systemImage: mark.pinned ? "pin.slash" : "pin")
        }
        Button(role: .destructive) {
          mark { $0.hidden = true }
        } label: {
          Label(.mobile("line.hide"), systemImage: "eye.slash")
        }
      }
    }
  }

  private func mark(_ change: (inout PanelLineMark) -> Void) {
    guard let ref else { return }
    var changed = mark
    change(&changed)
    Task { _ = try? await host.run(MarkPanelLine(ref, PanelLineKey(line), changed)) }
  }
}
