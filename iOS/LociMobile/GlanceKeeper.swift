import ActivityKit
import Foundation
import LociClient
import LociGlance
import LociModel
import WidgetKit

/// Keeps the widgets and live activities up with the Mac while the app runs: writes the glance when what it
/// shows changes, sends the ticks made in widgets once the Mac is reachable, and starts and ends the countdown
/// and the answering activity.
@MainActor
final class GlanceKeeper {
  private let folder: MachineFolder
  private let host: any LociModel.Host
  private let writer = GlanceWriter()
  private var mac: PairedMachine
  private var active = true
  private var column: PanelColumn?
  private var cards: [NextUp] = []
  private var companion = "Loci"
  private var picture: Data?
  private var turn: Timestamp?
  private var writing: Task<Void, Never>?

  init(folder: MachineFolder, host: any LociModel.Host, mac: PairedMachine) {
    self.folder = folder
    self.host = host
    self.mac = mac
  }

  /// Follows the Mac for as long as the calling task runs.
  func run() async {
    await withTaskGroup(of: Void.self) { group in
      group.addTask { await self.follow(WatchPanelColumn(of: .chat)) { $0.column = $1 } }
      group.addTask { await self.follow(WatchNextUps(of: .chat)) { $0.cards = $1 } }
      group.addTask { await self.follow(CompanionName()) { $0.companion = $1 } }
      group.addTask { await self.followAvatar() }
      group.addTask {
        await self.follow(OneConversation(.main)) { keeper, conversation in
          keeper.turn = conversation.turn?.startedAt
          Task { await keeper.stepReply() }
        }
      }
    }
  }

  /// The Mac's link changed: once it is connected, the waiting ticks go to it.
  func reached(_ mac: PairedMachine) async {
    self.mac = mac
    guard mac.link.isConnected else { return }
    await sendWaiting()
    await PushSetup.ask()
    await register()
    await write()
  }

  /// The app came to the front or left it: coming to the front sends what waits for the Mac; leaving writes the
  /// glance at once, so the widgets show the latest.
  func activeChanged(_ active: Bool) async {
    self.active = active
    if active {
      await sendWaiting()
      await stepReply()
    } else {
      writing?.cancel()
      await write()
    }
  }

  /// What was done outside the app goes to the Mac once it is connected: ticks made in a widget and answers given
  /// on a notification, each time Loci comes to the front, not only when the link comes back.
  private func sendWaiting() async {
    guard mac.link.isConnected else { return }
    await TickSender.send(from: folder, on: mac.machine.id, to: host)
    await ActionSender.send(from: folder, on: mac.machine.id, to: host)
  }

  private func follow<S: Subscription>(_ subscription: S, apply: @escaping @MainActor (GlanceKeeper, S.Value) -> Void)
    async
  {
    for await feed in host.subscribe(subscription) {
      guard case .value(let value) = feed else { continue }
      apply(self, value)
      soon()
    }
  }

  private func followAvatar() async {
    for await feed in host.subscribe(LociAvatar()) {
      guard case .value(let avatar) = feed else { continue }
      let thumbnail: Data? =
        if let data = avatar?.data {
          await writer.thumbnail(of: data)
        } else {
          nil
        }
      picture = thumbnail
      soon()
    }
  }

  /// Writes after things settle for two seconds, so a reply streaming in does not rewrite the file each word.
  private func soon() {
    writing?.cancel()
    writing = Task {
      guard (try? await Task.sleep(for: .seconds(2))) != nil else { return }
      await write()
    }
  }

  private func write() async {
    let deadlines = await writer.write(
      folder: folder, mac: mac.machine, online: mac.link.isConnected, companion: companion, avatar: picture,
      column: column, cards: cards, at: Timestamp(.now))
    WidgetCenter.shared.reloadAllTimelines()
    await showDeadline(DeadlinePick.next(deadlines, at: Timestamp(.now)))
  }

  private func showDeadline(_ deadline: GlanceDeadline?) async {
    let shown = Activity<DeadlineActivity>.activities
    for activity in shown where activity.attributes.card != deadline?.id {
      await activity.end(nil, dismissalPolicy: .immediate)
    }
    guard active, let deadline, !shown.contains(where: { $0.attributes.card == deadline.id }) else { return }
    let state = DeadlineActivity.ContentState(what: deadline.what, deadline: deadline.deadline, since: deadline.since)
    let activity = PushSetup.request(
      DeadlineActivity(card: deadline.id, companion: companion),
      content: ActivityContent(state: state, staleDate: deadline.deadline.date))
    follow(activity, as: .countdown(deadline.id))
  }

  private func stepReply() async {
    let shown = Activity<ReplyActivity>.activities
    let step = ReplyActivityRule.step(
      shown: shown.first?.content.state.startedAt, turn: turn, active: active, at: Timestamp(.now))
    switch step {
    case .none: return
    case .end:
      for activity in shown { await activity.end(nil, dismissalPolicy: .immediate) }
    case .start(let startedAt):
      for activity in shown { await activity.end(nil, dismissalPolicy: .immediate) }
      let activity = PushSetup.request(
        ReplyActivity(companion: companion),
        content: ActivityContent(
          state: ReplyActivity.ContentState(startedAt: startedAt),
          staleDate: ReplyActivityRule.ends(startedAt: startedAt).date))
      follow(activity, as: .reply)
    }
  }

  /// Tells the Mac how to push to this phone, with the tokens of its live activities, once it is connected. A Mac
  /// too old for pushes is not asked.
  private func register() async {
    guard mac.link.isConnected, let registration = await writer.pushRegistration(from: folder) else { return }
    _ = try? await host.run(RegisterPush(registration))
  }

  /// Keeps each token Apple gives the activity, and tells the Mac, so its pushes can change and end it.
  private func follow<Attributes: ActivityAttributes>(
    _ activity: Activity<Attributes>?, as kind: ActivityToken.Activity
  ) {
    guard let activity else { return }
    Task {
      for await token in activity.pushTokenUpdates {
        await writer.keepActivityToken(ActivityToken(kind, token: token), in: folder)
        await register()
      }
    }
  }
}

/// Runs glance assembly, thumbnail resizing, and shared-container JSON disk I/O off the main actor.
private actor GlanceWriter {
  func write(
    folder: MachineFolder, mac: Machine, online: Bool, companion: String, avatar: Data?, column: PanelColumn?,
    cards: [NextUp], at now: Timestamp
  ) -> [GlanceDeadline] {
    let order = folder.panelOrder(on: mac.id).order(of: .chat)
    let glance = Glance.make(
      mac: mac, online: online, companion: companion, avatar: avatar, column: column, order: order, cards: cards,
      at: now)
    if let data = try? glance.encoded() { try? folder.keepGlance(data) }
    return glance.deadlines
  }

  func thumbnail(of data: Data) -> Data? {
    Glance.thumbnail(of: data)
  }

  func pushRegistration(from folder: MachineFolder) -> PushRegistration? {
    folder.pushRegistration()
  }

  func keepActivityToken(_ token: ActivityToken, in folder: MachineFolder) {
    try? folder.keepActivityToken(token)
  }
}
