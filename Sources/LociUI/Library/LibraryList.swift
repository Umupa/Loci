import LociModel
import SwiftUI

struct LibraryList<Rows: View>: View {
  var sort: LibrarySort?
  var ascending = false
  var onSort: ((LibrarySort) -> Void)?
  @ViewBuilder let rows: Rows

  var body: some View {
    VStack(spacing: 0) {
      LibraryColumns {
        Color.clear
        header(.loci("library.title"), for: .title)
        Text(.loci("library.source"))
        Text(.loci("library.kind"))
        header(.loci("library.added"), for: .added)
        header(.loci("library.position"), for: .recent)
      }
      .font(.system(size: 11, weight: .medium))
      .foregroundStyle(Palette.inkMuted)
      .lineLimit(1)
      .frame(height: 28)
      .padding(.horizontal, 8)
      Rectangle().fill(Palette.lineStrong).frame(height: Size.hairline)
      LazyVStack(spacing: 0) { rows }
    }
  }

  @ViewBuilder private func header(_ title: LocalizedStringResource, for column: LibrarySort) -> some View {
    if let onSort {
      Button {
        onSort(column)
      } label: {
        HStack(spacing: 4) {
          Text(title)
          if sort == column {
            Image(systemName: ascending ? "chevron.up" : "chevron.down")
              .font(.system(size: 8.5, weight: .semibold))
              .foregroundStyle(Palette.inkMuted)
          }
        }
        .foregroundStyle(sort == column ? Palette.ink : Palette.inkMuted)
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
    } else {
      Text(title)
    }
  }
}

struct LibraryRow: View {
  let item: Item
  let reading: ReadingState?
  let chosen: Bool
  let renamed: ((String?) -> Void)?
  var job: Job?
  var actions: CardActions?
  var snippet: String?
  @State private var hovering = false

  private var state: CardState { CardState(job) }

  var body: some View {
    LibraryColumns {
      Cover(item: item, corner: Radius.thumbnail, squareInset: nil, edge: 56, watch: state.isBusy)
        .frame(width: 56, height: 35)
        .accessibilityHidden(true)
      titleCell
      Group {
        if let source = item.sourceName {
          Text(verbatim: source)
        } else {
          Text(.loci("link.files"))
        }
        Text(Messages.name(of: ItemKind(item.kind)))
        Text(item.id.createdAt, format: .dateTime.year().month(.twoDigits).day(.twoDigits))
          .monospacedDigit()
          .help(Text(item.id.createdAt, format: .dateTime.year().month().day().hour().minute()))
      }
      .font(.system(size: 12))
      .foregroundStyle(Palette.inkMuted)
      statusCell
    }
    .lineLimit(1)
    .frame(height: 54)
    .padding(.horizontal, 8)
    .background {
      RoundedRectangle(cornerRadius: Radius.row).fill(chosen ? Palette.Marked.wash : hovering ? Palette.fill : .clear)
    }
    .overlay(alignment: .bottom) {
      Rectangle().fill(Palette.line).frame(height: Size.hairline).padding(.leading, 76)
    }
    .contentShape(Rectangle())
    .onHover { hovering = $0 }
  }

  @ViewBuilder private var titleCell: some View {
    let font = Font.system(size: 13.5, weight: .medium)
    if let renamed {
      TitleField(title: item.title, font: font, ink: Palette.ink, done: renamed)
    } else if let snippet, !snippet.isEmpty {
      VStack(alignment: .leading, spacing: 2) {
        Text(verbatim: item.title).font(font).foregroundStyle(Palette.ink)
        Text(verbatim: snippet).font(.system(size: 11.5)).foregroundStyle(Palette.inkMuted)
      }
    } else {
      Text(verbatim: item.title).font(font).foregroundStyle(Palette.ink)
    }
  }

  @ViewBuilder private var statusCell: some View {
    if let job, state.isBusy {
      busyStatus(job)
    } else if let position = Self.readingPosition(reading) {
      position
        .font(.system(size: 12))
        .monospacedDigit()
        .foregroundStyle(Palette.inkMuted)
    }
  }

  @ViewBuilder private func busyStatus(_ job: Job) -> some View {
    if case .needs(let fix) = state {
      HStack(spacing: 4) {
        if let actions {
          Button {
            actions.fix(fix, item)
          } label: {
            fix.label
          }
          .buttonStyle(PushStyle())
          .fixedSize()
          .changesData(fix.changesData)
          IconButton(symbol: "xmark", title: .loci("job.cancel"), size: 22, symbolSize: 10) {
            actions.dismissJob(item)
          }
        } else {
          Text(JobLine(job).shortLabel).font(.system(size: 11.5, weight: .medium)).foregroundStyle(Palette.failure)
        }
      }
    } else {
      HStack(spacing: 6) {
        VStack(alignment: .leading, spacing: 4) {
          HStack(spacing: 4) {
            Text(busyStageName)
              .font(.system(size: 11, weight: .medium))
              .foregroundStyle(state.isPaused ? Palette.inkMuted : Palette.ink)
            Spacer(minLength: 0)
            if let share = busyShare {
              Text(verbatim: StageRuler.percent(share))
                .font(.system(size: 11).monospacedDigit())
                .foregroundStyle(state.isPaused ? Palette.inkMuted : Palette.Active.text)
            }
          }
          StageRuler(segments: StageRuler.segments(of: job, kind: item.kind), size: .compact)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        if let actions, hovering || state.isPaused {
          HStack(spacing: 2) {
            if state.isPaused {
              IconButton(symbol: "play.fill", title: .loci("job.resume"), size: 22, symbolSize: 10) {
                actions.resume(item)
              }
            } else {
              IconButton(symbol: "pause.fill", title: .loci("job.pause"), size: 22, symbolSize: 10) {
                actions.pause(item)
              }
            }
            IconButton(symbol: "xmark", title: .loci("job.cancel"), size: 22, symbolSize: 10) {
              actions.cancel(item)
            }
          }
        }
      }
    }
  }

  private var busyStageName: LocalizedStringResource {
    switch state {
    case .working(let stage, _): stage.name
    case .queued: .loci("job.queued")
    case .paused: .loci("job.paused")
    case .ready, .needs: .loci("job.queued")
    }
  }

  private var busyShare: Fraction? {
    switch state {
    case .working(_, let share), .paused(let share): share
    case .ready, .queued, .needs: nil
    }
  }

  /// Where the reader left off; `nil` where there is no place to show, which leaves the cell empty.
  static func readingPosition(_ reading: ReadingState?) -> Text? {
    if reading?.finished == true { return Text(.loci("talk.finished")) }
    guard case .item(_, let anchor)? = reading?.position else { return nil }
    switch anchor {
    case .whole: return nil
    case .time(let span): return Text(verbatim: MediaTime.text(span.start))
    case .quote(let quote): return Text(verbatim: quote.text)
    case .page(let region): return Text(.loci("library.page \(region.page)"))
    case .lines(let code):
      let file = code.path.split(separator: "/").last ?? Substring(code.path)
      return Text(verbatim: "\(file):\(code.lines.lowerBound)")
    case .spot(let spot): return Text(spot.share.value, format: .percent.precision(.fractionLength(0)))
    }
  }
}

extension JobLine {
  fileprivate var shortLabel: LocalizedStringResource {
    switch self {
    case .action(_, let problem?): problem.summary
    case .action, .working, .none: .loci("job.retry")
    }
  }
}

private struct LibraryColumns: Layout {
  private let gap: CGFloat = 12

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    CGSize(width: proposal.width ?? 640, height: proposal.height ?? 0)
  }

  func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
    var x = bounds.minX
    for (view, width) in zip(subviews, widths(in: bounds.width)) {
      view.place(
        at: CGPoint(x: x, y: bounds.midY), anchor: .leading, proposal: ProposedViewSize(width: width, height: nil))
      x += width + gap
    }
  }

  private func widths(in width: CGFloat) -> [CGFloat] {
    let room = max(0, width - 56 - 56 - 92 - gap * 5)
    return [56, room * 0.50, room * 0.22, 56, 92, room * 0.28]
  }
}
