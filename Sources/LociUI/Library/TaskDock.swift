import LociModel
import SwiftUI

/// Actions the task dock can run on a key-point picking task.
struct KeyPointDockActions {
  let pause: (Item) -> Void
  let resume: (Item) -> Void
  let cancel: (Item) -> Void

  @MainActor static func on(_ host: any LociModel.Host, failed: ShowFailure) -> KeyPointDockActions {
    func run<C: Command>(_ command: C) {
      Task {
        do throws(HostError) {
          _ = try await host.run(command)
        } catch {
          failed(error)
        }
      }
    }
    return KeyPointDockActions(
      pause: { run(PauseKeyPoints(item: $0.id)) },
      resume: { run(ResumeKeyPoints(item: $0.id)) },
      cancel: { run(CancelKeyPoints(item: $0.id)) })
  }
}

/// One entry in the unified task dock: either a pipeline job or key-point picking on an item.
enum DockTask: Identifiable, Equatable {
  case job(Job)
  case keyPoints(item: EntityID, picking: KeyPointPicking)

  var id: String {
    switch self {
    case .job(let job): "job-\(job.item.description)"
    case .keyPoints(let item, _): "kp-\(item.description)"
    }
  }

  var itemID: EntityID {
    switch self {
    case .job(let job): job.item
    case .keyPoints(let item, _): item
    }
  }

  var isRunning: Bool {
    switch self {
    case .job(let job):
      if case .running = job.state { true } else { false }
    case .keyPoints(_, let picking): picking.isRunning
    }
  }

  var hasRunningProgress: Bool {
    switch self {
    case .job(let job):
      if case .running(_?, _) = job.state { true } else { false }
    case .keyPoints(_, let picking): picking.isRunning && picking.progress != nil
    }
  }

  var holdsCapsule: Bool {
    switch self {
    case .job(let job):
      if case .failed = job.state { false } else { true }
    case .keyPoints(_, let picking):
      picking.isRunning || picking.isPaused
    }
  }
}

/// Floating at the foot of the gallery while there is work: a glass capsule with a ring for how far the task
/// in front has got, its title and stage ruler, and the other tasks' covers stacked. Clicked, it opens upward
/// into the list of every task.
struct TaskDock: View {
  @Environment(\.standIns) private var standIns
  @Environment(\.host) private var host
  @Environment(\.showFailure) private var showFailure
  let jobs: [Job]
  let items: [EntityID: Item]
  let actions: CardActions
  /// Optional override for tests and snapshots; when `nil`, the dock subscribes to `AllKeyPointPicking`.
  var picking: [EntityID: KeyPointPicking]?
  var keyPointActions: KeyPointDockActions?
  var externalOpen: Binding<Bool>?
  @State private var localOpen = false
  @State private var pickingFeed: Feed<[EntityID: KeyPointPicking]>?

  /// The task in front, the one furthest along of those running, then the rest in order; `nil` when no work is
  /// under way, as a failed task waits on its own card rather than holding the capsule open.
  static func arrange(_ jobs: [Job]) -> (lead: Job, rest: [Job])? {
    let running = jobs.filter { if case .running = $0.state { true } else { false } }
    guard
      let lead = running.first(where: { if case .running(_?, _) = $0.state { true } else { false } }) ?? running.first
        ?? jobs.first(where: { if case .failed = $0.state { false } else { true } })
    else { return nil }
    return (lead, jobs.filter { $0.item != lead.item })
  }

  /// Arranges pipeline jobs and active key-point picking tasks together for the dock.
  static func arrange(
    jobs: [Job], picking: [EntityID: KeyPointPicking]
  ) -> (lead: DockTask, rest: [DockTask])? {
    let kpTasks =
      picking
      .filter { $0.value.isRunning || $0.value.isPaused }
      .sorted { $0.key.description < $1.key.description }
      .map { DockTask.keyPoints(item: $0.key, picking: $0.value) }
    let all = jobs.map(DockTask.job) + kpTasks
    let running = all.filter(\.isRunning)
    guard
      let lead = running.first(where: \.hasRunningProgress) ?? running.first ?? all.first(where: \.holdsCapsule)
    else { return nil }
    return (lead, all.filter { $0.id != lead.id })
  }

  /// How much of the foot of the gallery the dock covers, with its margin, so the last row can scroll clear.
  static let room: CGFloat = 56 + 20 + 12

  /// How much of all the job's work is done, from its ruler.
  static func overall(_ job: Job, kind: Item.Kind) -> Double {
    let segments = StageRuler.segments(of: job, kind: kind)
    let total = segments.map(\.weight).reduce(0, +)
    guard total > 0 else { return 0 }
    let done = segments.map { segment -> Double in
      switch segment.mark {
      case .done: segment.weight
      case .running(let progress?): segment.weight * progress.value
      default: 0
      }
    }
    return done.reduce(0, +) / total
  }

  static func overall(_ task: DockTask, kind: Item.Kind) -> Double {
    switch task {
    case .job(let job): overall(job, kind: kind)
    case .keyPoints(_, let picking): picking.progress?.value ?? 0
    }
  }

  private var resolvedPicking: [EntityID: KeyPointPicking] {
    picking ?? pickingFeed?.value ?? [:]
  }

  private var shownJobs: [Job] { jobs.filter { items[$0.item] != nil } }

  private var shownPicking: [EntityID: KeyPointPicking] {
    resolvedPicking.filter { items[$0.key] != nil }
  }

  private var resolvedKeyPointActions: KeyPointDockActions {
    keyPointActions ?? KeyPointDockActions.on(host, failed: showFailure)
  }

  private var isOpen: Bool {
    (externalOpen?.wrappedValue ?? localOpen) || standIns?.taskDockOpen == true
  }

  private func setOpen(_ value: Bool) {
    if let externalOpen {
      externalOpen.wrappedValue = value
    } else {
      localOpen = value
    }
  }

  var body: some View {
    let arranged = Self.arrange(jobs: shownJobs, picking: shownPicking)
    Group {
      if let (lead, rest) = arranged, let item = items[lead.itemID] {
        let all = [lead] + rest
        VStack(spacing: 8) {
          if isOpen {
            TaskList(tasks: all, items: items, actions: actions, keyPointActions: resolvedKeyPointActions)
              .changesData()
              .transition(.scale(scale: 0.96, anchor: .bottom).combined(with: .opacity).combined(with: .offset(y: 16)))
          }
          capsule(lead: lead, item: item, rest: rest)
        }
        .frame(maxWidth: Size.taskDock)
        .padding(.horizontal, Spacing.m)
        .animation(Motion.dock, value: isOpen)
        .background(
          WindowKeys(whileTyping: true) { event in
            guard isOpen, event.charactersIgnoringModifiers == "\u{1B}" else { return false }
            setOpen(false)
            return true
          })
      }
    }
    .modifier(SubscribePicking(enabled: picking == nil, into: $pickingFeed))
  }

  private func capsule(lead: DockTask, item: Item, rest: [DockTask]) -> some View {
    Button {
      setOpen(!isOpen)
    } label: {
      HStack(spacing: 12) {
        ring(lead, item: item)
        VStack(alignment: .leading, spacing: 6) {
          Text(verbatim: item.title).font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.ink)
            .lineLimit(1)
          taskProgress(lead, kind: item.kind)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        stack(rest)
        Image(systemName: "chevron.up")
          .font(.system(size: 12, weight: .semibold))
          .foregroundStyle(Palette.inkMuted)
          .rotationEffect(.degrees(isOpen ? 180 : 0))
          .frame(width: Size.iconButton, height: Size.iconButton)
      }
      .padding(.leading, 10)
      .padding(.trailing, 8)
      .frame(height: 56)
      .contentShape(Capsule(style: .circular))
    }
    .buttonStyle(.plain)
    .glassPanel(in: Capsule(style: .circular))
    .accessibilityLabel(Text(.loci("dock.expand")))
  }

  @ViewBuilder private func taskProgress(_ task: DockTask, kind: Item.Kind) -> some View {
    switch task {
    case .job(let job):
      StageRuler(segments: StageRuler.segments(of: job, kind: kind))
    case .keyPoints(_, let picking):
      KeyPointRuler(picking: picking)
    }
  }

  private func ring(_ task: DockTask, item: Item) -> some View {
    let share = Self.overall(task, kind: item.kind)
    return ZStack {
      Circle().stroke(Palette.fillStrong, lineWidth: 3)
      Circle().trim(from: 0, to: share)
        .stroke(Palette.Active.fill, style: StrokeStyle(lineWidth: 3, lineCap: .round))
        .rotationEffect(.degrees(-90))
      GalleryArt(item: item, edge: 24).frame(width: 24, height: 24).clipShape(Circle())
    }
    .frame(width: 36, height: 36)
    .animation(Motion.standard, value: share)
  }

  @ViewBuilder private func stack(_ rest: [DockTask]) -> some View {
    let shown = rest.prefix(2).compactMap { items[$0.itemID] }
    if !shown.isEmpty {
      HStack(spacing: -8) {
        ForEach(Array(shown.enumerated()), id: \.offset) { _, item in
          GalleryArt(item: item, edge: 30).blur(radius: 2).drawingGroup()
            .frame(width: 30, height: 20)
            .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(Palette.surface, lineWidth: 2))
        }
        if rest.count > shown.count {
          Text(verbatim: "+\(rest.count - shown.count)").font(.system(size: 11.5).monospacedDigit())
            .foregroundStyle(Palette.inkMuted).padding(.leading, 14)
        }
      }
    }
  }
}

private struct SubscribePicking: ViewModifier {
  let enabled: Bool
  @Binding var into: Feed<[EntityID: KeyPointPicking]>?

  func body(content: Content) -> some View {
    if enabled {
      content.subscribing(AllKeyPointPicking(), into: $into)
    } else {
      content
    }
  }
}
