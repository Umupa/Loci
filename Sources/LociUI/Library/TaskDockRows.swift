import LociModel
import SwiftUI

/// Every task as a row: a small cover, the title over its stage ruler, and on the right what can be done.
struct TaskList: View {
  let tasks: [DockTask]
  let items: [EntityID: Item]
  let actions: CardActions
  let keyPointActions: KeyPointDockActions

  var body: some View {
    ScrollView {
      VStack(spacing: 2) {
        ForEach(tasks) { task in
          if let item = items[task.itemID] {
            TaskRow(task: task, item: item, actions: actions, keyPointActions: keyPointActions)
          }
        }
      }
      .padding(6)
    }
    .scrollIndicators(.never)
    .frame(maxHeight: 340)
    .fixedSize(horizontal: false, vertical: true)
    .glassPanel(in: RoundedRectangle(cornerRadius: 20, style: .continuous))
  }
}

private struct TaskRow: View {
  @Environment(\.standIns) private var standIns
  let task: DockTask
  let item: Item
  let actions: CardActions
  let keyPointActions: KeyPointDockActions
  @State private var pointing = false

  private var lit: Bool { pointing || standIns?.pointedCard == item.id }

  var body: some View {
    HStack(spacing: 12) {
      GalleryArt(item: item, edge: 64).blur(radius: 3).brightness(-0.08).drawingGroup()
        .frame(width: 64, height: 40)
        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
      VStack(alignment: .leading, spacing: 7) {
        Text(verbatim: item.title).font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.ink).lineLimit(1)
        progress
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      trailing
    }
    .padding(8)
    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(lit ? Palette.fill : .clear))
    .contentShape(Rectangle())
    .onHover { pointing = $0 }
  }

  @ViewBuilder private var progress: some View {
    switch task {
    case .job(let job):
      StageRuler(segments: StageRuler.segments(of: job, kind: item.kind))
    case .keyPoints(_, let picking):
      KeyPointRuler(picking: picking)
    }
  }

  @ViewBuilder private var trailing: some View {
    switch task {
    case .job(let job):
      let state = CardState(job)
      if case .needs(let fix) = state {
        HStack(spacing: 4) {
          Button {
            actions.fix(fix, item)
          } label: {
            fix.label
          }
          .buttonStyle(PushStyle()).fixedSize()
          .changesData(fix.changesData)
          IconButton(symbol: "xmark", title: .loci("job.cancel"), size: 26, symbolSize: 12) {
            actions.dismissJob(item)
          }
        }
      } else {
        HStack(spacing: 2) {
          if case .paused = state {
            IconButton(symbol: "play.fill", title: .loci("job.resume"), size: 26, symbolSize: 12) {
              actions.resume(item)
            }
          } else {
            IconButton(symbol: "pause.fill", title: .loci("job.pause"), size: 26, symbolSize: 12) {
              actions.pause(item)
            }
          }
          IconButton(symbol: "xmark", title: .loci("job.cancel"), size: 26, symbolSize: 12) { actions.cancel(item) }
        }
        .opacity(lit ? 1 : 0)
      }
    case .keyPoints(_, let picking):
      HStack(spacing: 2) {
        if picking.isPaused {
          IconButton(symbol: "play.fill", title: .loci("job.resume"), size: 26, symbolSize: 12) {
            keyPointActions.resume(item)
          }
        } else {
          IconButton(symbol: "pause.fill", title: .loci("job.pause"), size: 26, symbolSize: 12) {
            keyPointActions.pause(item)
          }
        }
        IconButton(symbol: "xmark", title: .loci("job.cancel"), size: 26, symbolSize: 12) {
          keyPointActions.cancel(item)
        }
      }
      .opacity(lit || picking.isPaused ? 1 : 0)
    }
  }
}

/// Progress bar and stage/count line for a key-point picking task inside the task dock.
struct KeyPointRuler: View {
  @Environment(\.reducesMotion) private var reduceMotion
  @Environment(\.controlActiveState) private var activeState
  @Environment(\.pageCovered) private var pageCovered
  @Environment(\.colorScheme) private var colorScheme
  let picking: KeyPointPicking

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      bar
      HStack(spacing: 6) {
        Text(label)
          .font(.system(size: 11, weight: picking.isRunning ? .semibold : .regular))
          .foregroundStyle(picking.isRunning ? Palette.ink : Palette.inkMuted)
        if let progress = picking.progress {
          Text(verbatim: StageRuler.percent(progress))
            .font(.system(size: 11).monospacedDigit())
            .foregroundStyle(picking.isRunning ? Palette.Active.text : Palette.inkMuted)
        }
        if let counts = picking.counts {
          Text(verbatim: "\(counts.done)/\(counts.total)")
            .font(.system(size: 11).monospacedDigit())
            .foregroundStyle(Palette.inkMuted)
        }
      }
      .lineLimit(1)
    }
  }

  private var label: LocalizedStringResource {
    if picking.isPaused { return .loci("dock.keyPointsPaused") }
    switch picking.stage {
    case .merging: return .loci("dock.keyPointsMerging")
    case .analyzing, nil: return .loci("dock.keyPointsAnalyzing")
    }
  }

  private var bar: some View {
    let shape = Capsule(style: .circular)
    let value = picking.progress?.value ?? (picking.isPaused ? 1 : 0)
    return
      shape
      .fill(Palette.fillStrong)
      .overlay(alignment: .leading) {
        GeometryReader { frame in
          if picking.isPaused {
            ZStack(alignment: .leading) {
              shape.fill(Palette.inkMuted.opacity(0.16))
              Hatch().foregroundStyle(Palette.inkMuted.opacity(colorScheme == .dark ? 0.75 : 0.65))
            }
            .frame(width: frame.size.width * value)
          } else {
            shape.fill(Palette.Active.fill).frame(width: frame.size.width * value)
            if !reduceMotion {
              TimelineView(
                .animation(minimumInterval: 1.0 / 30.0, paused: activeState == .inactive || pageCovered)
              ) { context in
                let phase = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.8) / 1.8
                LinearGradient(
                  colors: [.white.opacity(0), .white.opacity(0.6), .white.opacity(0)],
                  startPoint: .leading, endPoint: .trailing
                )
                .frame(width: frame.size.width * 0.4)
                .offset(x: -frame.size.width * 0.4 + frame.size.width * 1.5 * phase)
              }
              .allowsHitTesting(false)
            }
          }
        }
      }
      .clipShape(shape)
      .frame(height: 4)
  }
}
